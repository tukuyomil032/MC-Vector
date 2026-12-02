//! Proxy network setup shared by the Tauri and Native editions (OP-SRV-023).
//!
//! Each backend server gets `online-mode=false` and a unique `server-port`
//! (from 25566 upward, skipping the proxy's own port), and its registry entry
//! follows the new port. The change is all or nothing: every replacement file
//! is staged before any original is moved, and a failure after the first move
//! restores every original file and leaves the registry as it was.

use std::collections::{HashMap, HashSet};
use std::fmt;
use std::fs::{self, OpenOptions};
use std::io::{ErrorKind, Write};
use std::path::{Path, PathBuf};

use serde::Serialize;
use uuid::Uuid;

use crate::error::{CoreError, CoreErrorCode};
use crate::managed_path::{
    is_link_or_reparse_point, resolve_managed_request, ManagedPathRequest, ManagedRoot,
};
use crate::operations::{OperationKind, ServerOperationManager};
use crate::properties::{
    patch_properties, PropertiesError, PropertiesErrorKind, MAX_PROPERTIES_BYTES,
};
use crate::registry::{JsonNumber, MinecraftServer, ServerRegistry};

/// Backend `i` gets `BACKEND_PORT_START` plus `i`, skipping the proxy port.
pub const BACKEND_PORT_START: u16 = 25_566;

const PROXY_SOFTWARE: [&str; 3] = ["velocity", "waterfall", "bungeecord"];

/// The port a backend server listens on behind the proxy.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ProxyBackendPort {
    pub server_id: String,
    pub port: u16,
}

/// Points `backend_server_ids` at a proxy listening on `proxy_port`.
///
/// Returns the port given to each backend, in request order. An error leaves
/// every backend's `server.properties` and the registry unchanged.
pub async fn configure_proxy_network(
    operations: &ServerOperationManager,
    app_data_dir: PathBuf,
    registry: ServerRegistry,
    proxy_software: String,
    proxy_port: u16,
    backend_server_ids: Vec<String>,
) -> Result<Vec<ProxyBackendPort>, CoreError> {
    if proxy_port == 0 {
        return Err(CoreError::new(
            CoreErrorCode::ProxyInvalidPort,
            "Proxy port must be between 1 and 65535",
        ));
    }
    if !is_proxy_software(&proxy_software) {
        return Err(CoreError::new(
            CoreErrorCode::ProxyInvalidRequest,
            "Unsupported proxy software",
        ));
    }
    let backend_ids = normalized_backend_ids(backend_server_ids)?;
    let ports = allocate_backend_ports(proxy_port, backend_ids.len())?;

    let _guards = operations
        .acquire_many(
            backend_ids.iter().map(String::as_str),
            OperationKind::FileMutation,
        )
        .await
        .map_err(|message| CoreError::new(CoreErrorCode::ServerOperationFailed, message))?;
    tokio::task::spawn_blocking(move || {
        configure_backends(&app_data_dir, &registry, &backend_ids, &ports)
    })
    .await
    .map_err(|error| CoreError::internal(format!("Proxy network task failed: {error}")))?
}

fn is_proxy_software(software: &str) -> bool {
    PROXY_SOFTWARE.contains(&software.trim().to_ascii_lowercase().as_str())
}

fn normalized_backend_ids(server_ids: Vec<String>) -> Result<Vec<String>, CoreError> {
    let mut seen = HashSet::new();
    let mut normalized = Vec::with_capacity(server_ids.len());
    for server_id in server_ids {
        let server_id = server_id.trim().to_string();
        if server_id.is_empty() {
            return Err(CoreError::new(
                CoreErrorCode::ProxyInvalidRequest,
                "Backend server IDs must be non-empty",
            ));
        }
        if !seen.insert(server_id.clone()) {
            return Err(CoreError::new(
                CoreErrorCode::ProxyInvalidRequest,
                format!("Backend server {server_id} is listed more than once"),
            ));
        }
        normalized.push(server_id);
    }
    Ok(normalized)
}

/// The first `count` ports from `BACKEND_PORT_START` upward, skipping
/// `proxy_port`. Fails instead of handing out a port above 65535.
fn allocate_backend_ports(proxy_port: u16, count: usize) -> Result<Vec<u16>, CoreError> {
    let ports: Vec<u16> = (BACKEND_PORT_START..=u16::MAX)
        .filter(|port| *port != proxy_port)
        .take(count)
        .collect();
    if ports.len() < count {
        return Err(CoreError::new(
            CoreErrorCode::ProxyPortExhausted,
            "Too many backend servers for the supported port range",
        ));
    }
    Ok(ports)
}

fn configure_backends(
    app_data_dir: &Path,
    registry: &ServerRegistry,
    backend_ids: &[String],
    ports: &[u16],
) -> Result<Vec<ProxyBackendPort>, CoreError> {
    let registered = registry
        .get_servers()
        .map_err(|error| CoreError::new(CoreErrorCode::RegistryReadFailed, error))?;
    let by_id = registered
        .into_iter()
        .map(|server| (server.id.clone(), server))
        .collect::<HashMap<_, _>>();

    let mut updated_servers = Vec::with_capacity(backend_ids.len());
    let mut replacements = Vec::with_capacity(backend_ids.len());
    let mut result = Vec::with_capacity(backend_ids.len());
    for (server_id, &port) in backend_ids.iter().zip(ports) {
        let mut server = by_id.get(server_id).cloned().ok_or_else(|| {
            CoreError::new(
                CoreErrorCode::ServerNotFound,
                format!("Backend server {server_id} is not registered"),
            )
        })?;
        if is_proxy_software(&server.software) {
            return Err(CoreError::new(
                CoreErrorCode::ProxyBackendIsProxy,
                format!("Proxy server {server_id} cannot be configured as a backend"),
            ));
        }
        let path = server_properties_path(app_data_dir, server_id)?;
        let original = read_properties_text(&path, server_id)?;
        let updates = HashMap::from([
            ("online-mode".to_string(), "false".to_string()),
            ("server-port".to_string(), port.to_string()),
        ]);
        let patched = patch_properties(&original, &updates)
            .map_err(|error| properties_error(error, server_id))?;
        replacements.push(stage_replacement(
            server_id,
            FileReplacement {
                destination: path,
                content: patched,
            },
        )?);
        server.port = JsonNumber::from(port);
        updated_servers.push(server);
        result.push(ProxyBackendPort {
            server_id: server_id.clone(),
            port,
        });
    }

    commit_replacements(&mut replacements, registry, &updated_servers)?;
    Ok(result)
}

#[derive(Clone, Debug)]
struct FileReplacement {
    destination: PathBuf,
    content: String,
}

#[derive(Debug)]
struct StagedReplacement {
    server_id: String,
    destination: PathBuf,
    staging: PathBuf,
    rollback: PathBuf,
    original_exists: bool,
    original_moved: bool,
    new_installed: bool,
}

impl Drop for StagedReplacement {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.staging);
    }
}

fn backend_error(server_id: &str, code: CoreErrorCode, message: impl fmt::Display) -> CoreError {
    CoreError::new(code, format!("Backend server {server_id}: {message}"))
}

fn server_properties_path(app_data_dir: &Path, server_id: &str) -> Result<PathBuf, CoreError> {
    let request = ManagedPathRequest {
        root: ManagedRoot::Servers,
        server_id: Some(server_id.to_string()),
        relative_path: "server.properties".to_string(),
    };
    // Same mapping as properties.rs: managed-path refusals (including links) are I/O errors.
    let path = resolve_managed_request(app_data_dir, &request, false)
        .map_err(|message| backend_error(server_id, CoreErrorCode::PropertiesIo, message))?;

    let managed_root = app_data_dir.join("servers");
    let server_dir = managed_root.join(server_id);
    for directory in [&managed_root, &server_dir] {
        let metadata = fs::symlink_metadata(directory).map_err(|error| {
            backend_error(
                server_id,
                CoreErrorCode::ServerUnmanaged,
                format!("Failed to inspect managed server directory: {error}"),
            )
        })?;
        if is_link_or_reparse_point(&metadata) || !metadata.is_dir() {
            return Err(backend_error(
                server_id,
                CoreErrorCode::ServerUnmanaged,
                "Managed server directory is not a regular directory",
            ));
        }
    }
    match fs::symlink_metadata(&path) {
        Ok(metadata) if is_link_or_reparse_point(&metadata) || !metadata.is_file() => {
            Err(backend_error(
                server_id,
                CoreErrorCode::PropertiesInvalid,
                "server.properties is not a regular file",
            ))
        }
        Ok(_) => Ok(path),
        Err(error) if error.kind() == ErrorKind::NotFound => Ok(path),
        Err(error) => Err(backend_error(
            server_id,
            CoreErrorCode::PropertiesIo,
            format!("Failed to inspect server.properties: {error}"),
        )),
    }
}

/// A missing `server.properties` reads as empty, so the file is created.
fn read_properties_text(path: &Path, server_id: &str) -> Result<String, CoreError> {
    let metadata = match fs::symlink_metadata(path) {
        Ok(metadata) => metadata,
        Err(error) if error.kind() == ErrorKind::NotFound => return Ok(String::new()),
        Err(error) => {
            return Err(backend_error(
                server_id,
                CoreErrorCode::PropertiesIo,
                format!("Failed to inspect server.properties: {error}"),
            ))
        }
    };
    if is_link_or_reparse_point(&metadata) || !metadata.is_file() {
        return Err(backend_error(
            server_id,
            CoreErrorCode::PropertiesInvalid,
            "server.properties is not a regular file",
        ));
    }
    if metadata.len() > MAX_PROPERTIES_BYTES as u64 {
        return Err(backend_error(
            server_id,
            CoreErrorCode::PropertiesInvalid,
            "server.properties exceeds the read size limit",
        ));
    }
    let bytes = fs::read(path).map_err(|error| {
        backend_error(
            server_id,
            CoreErrorCode::PropertiesIo,
            format!("Failed to read server.properties: {error}"),
        )
    })?;
    String::from_utf8(bytes).map_err(|_| {
        backend_error(
            server_id,
            CoreErrorCode::PropertiesMalformed,
            "server.properties is not valid UTF-8",
        )
    })
}

fn properties_error(error: PropertiesError, server_id: &str) -> CoreError {
    let code = match error.kind {
        PropertiesErrorKind::Missing => CoreErrorCode::PropertiesMissing,
        PropertiesErrorKind::Malformed => CoreErrorCode::PropertiesMalformed,
        PropertiesErrorKind::Invalid => CoreErrorCode::PropertiesInvalid,
        PropertiesErrorKind::NotRegistered => CoreErrorCode::ServerNotFound,
        PropertiesErrorKind::Io => CoreErrorCode::PropertiesIo,
    };
    backend_error(server_id, code, error.message)
}

/// Writes the replacement next to the destination without touching the original.
fn stage_replacement(
    server_id: &str,
    replacement: FileReplacement,
) -> Result<StagedReplacement, CoreError> {
    let parent = replacement.destination.parent().ok_or_else(|| {
        backend_error(
            server_id,
            CoreErrorCode::ServerUnmanaged,
            "server.properties has no parent directory",
        )
    })?;
    let parent_metadata = fs::symlink_metadata(parent).map_err(|error| {
        backend_error(
            server_id,
            CoreErrorCode::PropertiesIo,
            format!("Failed to inspect server directory: {error}"),
        )
    })?;
    if is_link_or_reparse_point(&parent_metadata) || !parent_metadata.is_dir() {
        return Err(backend_error(
            server_id,
            CoreErrorCode::ServerUnmanaged,
            "Server properties parent is not a regular directory",
        ));
    }

    let staging = parent.join(format!(".server.properties-stage-{}", Uuid::new_v4()));
    let rollback = parent.join(format!(".server.properties-backup-{}", Uuid::new_v4()));
    let original_exists = match fs::symlink_metadata(&replacement.destination) {
        Ok(metadata) => {
            if is_link_or_reparse_point(&metadata) || !metadata.is_file() {
                return Err(backend_error(
                    server_id,
                    CoreErrorCode::PropertiesInvalid,
                    "server.properties is not a regular file",
                ));
            }
            true
        }
        Err(error) if error.kind() == ErrorKind::NotFound => false,
        Err(error) => {
            return Err(backend_error(
                server_id,
                CoreErrorCode::PropertiesIo,
                format!("Failed to inspect server.properties: {error}"),
            ))
        }
    };

    let mut staged_file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&staging)
        .map_err(|error| {
            backend_error(
                server_id,
                CoreErrorCode::PropertiesIo,
                format!("Failed to create server properties staging file: {error}"),
            )
        })?;
    let write_result = staged_file
        .write_all(replacement.content.as_bytes())
        .and_then(|()| staged_file.sync_all());
    drop(staged_file);
    if let Err(error) = write_result {
        let _ = fs::remove_file(&staging);
        return Err(backend_error(
            server_id,
            CoreErrorCode::PropertiesIo,
            format!("Failed to write server properties staging file: {error}"),
        ));
    }

    Ok(StagedReplacement {
        server_id: server_id.to_string(),
        destination: replacement.destination,
        staging,
        rollback,
        original_exists,
        original_moved: false,
        new_installed: false,
    })
}

/// Undoes every step that ran, newest first. The error text names the
/// servers whose files could not be put back.
fn rollback_replacements(replacements: &mut [StagedReplacement]) -> Result<(), String> {
    let mut failures = Vec::new();
    for replacement in replacements.iter_mut().rev() {
        if replacement.new_installed {
            if let Err(error) = fs::remove_file(&replacement.destination) {
                if error.kind() != ErrorKind::NotFound {
                    failures.push(format!(
                        "{}: could not remove updated server.properties: {error}",
                        replacement.server_id
                    ));
                }
            }
            replacement.new_installed = false;
        }
        if replacement.original_moved {
            match fs::rename(&replacement.rollback, &replacement.destination) {
                Ok(()) => replacement.original_moved = false,
                Err(error) => failures.push(format!(
                    "{}: could not restore the previous server.properties: {error}",
                    replacement.server_id
                )),
            }
        }
        let _ = fs::remove_file(&replacement.staging);
    }
    if failures.is_empty() {
        Ok(())
    } else {
        Err(format!(
            "; rollback was incomplete and manual recovery may be required: {}",
            failures.join("; ")
        ))
    }
}

/// Rolls back after a failed step and builds the error for the caller.
fn rolled_back_error(
    code: CoreErrorCode,
    message: String,
    replacements: &mut [StagedReplacement],
) -> CoreError {
    match rollback_replacements(replacements) {
        Ok(()) => CoreError::new(code, format!("{message}; no profile was changed")),
        Err(rollback) => CoreError::new(code, format!("{message}{rollback}")).with_retryable(false),
    }
}

fn commit_replacements(
    replacements: &mut [StagedReplacement],
    registry: &ServerRegistry,
    updated_servers: &[MinecraftServer],
) -> Result<(), CoreError> {
    for index in 0..replacements.len() {
        if replacements[index].original_exists {
            if let Err(error) = fs::rename(
                &replacements[index].destination,
                &replacements[index].rollback,
            ) {
                let message = format!(
                    "Backend server {}: failed to move the previous server.properties: {error}",
                    replacements[index].server_id
                );
                return Err(rolled_back_error(
                    CoreErrorCode::PropertiesIo,
                    message,
                    replacements,
                ));
            }
            replacements[index].original_moved = true;
        }

        if let Err(error) = fs::rename(
            &replacements[index].staging,
            &replacements[index].destination,
        ) {
            let message = format!(
                "Backend server {}: failed to install server.properties: {error}",
                replacements[index].server_id
            );
            return Err(rolled_back_error(
                CoreErrorCode::PropertiesIo,
                message,
                replacements,
            ));
        }
        replacements[index].new_installed = true;
    }

    if let Err(error) = registry.update_servers(updated_servers) {
        let affected = updated_servers
            .iter()
            .map(|server| server.id.as_str())
            .collect::<Vec<_>>()
            .join(", ");
        let message = format!("Failed to update the server registry for {affected}: {error}");
        return Err(rolled_back_error(
            CoreErrorCode::ServerOperationFailed,
            message,
            replacements,
        ));
    }

    for replacement in replacements.iter() {
        if replacement.original_moved {
            let _ = fs::remove_file(&replacement.rollback);
        }
        let _ = fs::remove_file(&replacement.staging);
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn sample_server(id: &str, software: &str, path: &Path) -> MinecraftServer {
        serde_json::from_value(json!({
            "id": id,
            "name": id,
            "version": "1.21",
            "software": software,
            "port": 25565,
            "memory": 2048,
            "path": path,
            "status": "offline"
        }))
        .expect("sample server should deserialize")
    }

    /// Creates the managed server folders first, then registers each server.
    fn registered_fixture(servers: &[(&str, &str)]) -> (tempfile::TempDir, ServerRegistry) {
        let directory = tempfile::tempdir().expect("test directory should be created");
        let app_data_dir = directory.path().join("app");
        for &(id, _) in servers {
            fs::create_dir_all(app_data_dir.join("servers").join(id))
                .expect("managed server directory should be created");
        }
        let registry = ServerRegistry::open(&app_data_dir).expect("registry should open");
        for &(id, software) in servers {
            let path = app_data_dir.join("servers").join(id);
            registry
                .add_server(&sample_server(id, software, &path))
                .expect("server should be registered");
        }
        (directory, registry)
    }

    fn app_dir(directory: &tempfile::TempDir) -> PathBuf {
        directory.path().join("app")
    }

    fn servers_dir(directory: &tempfile::TempDir) -> PathBuf {
        app_dir(directory).join("servers")
    }

    async fn configure(
        app_data_dir: &Path,
        registry: &ServerRegistry,
        software: &str,
        proxy_port: u16,
        server_ids: &[&str],
    ) -> Result<Vec<ProxyBackendPort>, CoreError> {
        configure_proxy_network(
            &ServerOperationManager::default(),
            app_data_dir.to_path_buf(),
            registry.clone(),
            software.to_string(),
            proxy_port,
            server_ids.iter().map(|id| id.to_string()).collect(),
        )
        .await
    }

    fn port_of(registry: &ServerRegistry, server_id: &str) -> JsonNumber {
        registry
            .get_servers()
            .expect("registry should read")
            .into_iter()
            .find(|server| server.id == server_id)
            .expect("server should be registered")
            .port
    }

    fn assert_no_staging_leftovers(server_dir: &Path) {
        for entry in fs::read_dir(server_dir).expect("server directory should read") {
            let name = entry.expect("directory entry should read").file_name();
            let name = name.to_string_lossy();
            assert!(
                !name.starts_with(".server.properties-"),
                "leftover file {name}"
            );
        }
    }

    #[test]
    fn backend_ports_start_at_25566_and_skip_the_proxy_port() {
        assert_eq!(
            allocate_backend_ports(25577, 3).unwrap(),
            vec![25566, 25567, 25568]
        );
        assert_eq!(
            allocate_backend_ports(25566, 2).unwrap(),
            vec![25567, 25568]
        );
        assert!(allocate_backend_ports(25577, 0).unwrap().is_empty());

        // With the default proxy port 25577, the 12th backend gets 25578.
        let twelve = allocate_backend_ports(25577, 12).unwrap();
        assert_eq!(twelve.len(), 12);
        assert_eq!(twelve[10], 25576);
        assert_eq!(twelve[11], 25578);
        assert!(!twelve.contains(&25577));
    }

    #[test]
    fn backend_ports_never_go_above_65535() {
        // 25566..=65535 holds 39970 ports; a proxy on 1 is outside that range.
        let all = allocate_backend_ports(1, 39_970).unwrap();
        assert_eq!(all.last(), Some(&65_535));
        assert_eq!(
            allocate_backend_ports(1, 39_971).unwrap_err().code,
            CoreErrorCode::ProxyPortExhausted
        );

        // A proxy on 65535 takes the last port out of the range.
        assert_eq!(
            allocate_backend_ports(65_535, 39_969).unwrap().last(),
            Some(&65_534)
        );
        assert_eq!(
            allocate_backend_ports(65_535, 39_970).unwrap_err().code,
            CoreErrorCode::ProxyPortExhausted
        );
    }

    #[tokio::test]
    async fn configures_backends_in_request_order_and_patches_each_properties_file() {
        let (directory, registry) =
            registered_fixture(&[("lobby", "Paper"), ("survival", "Paper")]);
        let app = app_dir(&directory);
        let lobby = servers_dir(&directory).join("lobby");
        let survival = servers_dir(&directory).join("survival");
        fs::write(
            lobby.join("server.properties"),
            "motd=Hello\nserver-port=25565\n",
        )
        .unwrap();

        let ports = configure(&app, &registry, "Velocity", 25577, &["lobby", "survival"])
            .await
            .expect("valid backends should be configured");

        assert_eq!(
            ports,
            vec![
                ProxyBackendPort {
                    server_id: "lobby".into(),
                    port: 25566,
                },
                ProxyBackendPort {
                    server_id: "survival".into(),
                    port: 25567,
                },
            ]
        );
        assert_eq!(
            fs::read_to_string(lobby.join("server.properties")).unwrap(),
            "motd=Hello\nserver-port=25566\nonline-mode=false\n"
        );
        // A missing file is treated as empty and then created.
        assert_eq!(
            fs::read_to_string(survival.join("server.properties")).unwrap(),
            "online-mode=false\nserver-port=25567\n"
        );
        assert_eq!(port_of(&registry, "lobby"), JsonNumber::from(25566));
        assert_eq!(port_of(&registry, "survival"), JsonNumber::from(25567));
        assert_no_staging_leftovers(&lobby);
        assert_no_staging_leftovers(&survival);
    }

    #[tokio::test]
    async fn rejects_invalid_requests_and_proxy_backends_without_touching_files() {
        let (directory, registry) =
            registered_fixture(&[("lobby", "Paper"), ("proxy-box", "Velocity")]);
        let app = app_dir(&directory);
        let lobby_path = servers_dir(&directory).join("lobby/server.properties");
        fs::write(&lobby_path, "server-port=25565\n").unwrap();

        assert_eq!(
            configure(&app, &registry, "Velocity", 0, &["lobby"])
                .await
                .unwrap_err()
                .code,
            CoreErrorCode::ProxyInvalidPort
        );
        assert_eq!(
            configure(&app, &registry, "Paper", 25577, &["lobby"])
                .await
                .unwrap_err()
                .code,
            CoreErrorCode::ProxyInvalidRequest
        );
        // IDs are trimmed before the duplicate check.
        let duplicate = configure(&app, &registry, "velocity", 25577, &["lobby", " lobby "])
            .await
            .unwrap_err();
        assert_eq!(duplicate.code, CoreErrorCode::ProxyInvalidRequest);
        assert!(duplicate.message.contains("lobby"));
        assert_eq!(
            configure(&app, &registry, "velocity", 25577, &["  "])
                .await
                .unwrap_err()
                .code,
            CoreErrorCode::ProxyInvalidRequest
        );
        assert_eq!(
            configure(&app, &registry, "velocity", 25577, &["ghost"])
                .await
                .unwrap_err()
                .code,
            CoreErrorCode::ServerNotFound
        );

        let proxy_error = configure(&app, &registry, "velocity", 25577, &["lobby", "proxy-box"])
            .await
            .unwrap_err();
        assert_eq!(proxy_error.code, CoreErrorCode::ProxyBackendIsProxy);
        assert!(proxy_error.message.contains("proxy-box"));

        assert_eq!(
            fs::read_to_string(&lobby_path).unwrap(),
            "server-port=25565\n"
        );
        assert_eq!(port_of(&registry, "lobby"), JsonNumber::from(25565));
        assert_no_staging_leftovers(&servers_dir(&directory).join("lobby"));
    }

    #[tokio::test]
    async fn a_later_file_failure_changes_no_backend() {
        let (directory, registry) =
            registered_fixture(&[("lobby", "Paper"), ("survival", "Paper")]);
        let app = app_dir(&directory);
        let lobby_path = servers_dir(&directory).join("lobby/server.properties");
        let survival_path = servers_dir(&directory).join("survival/server.properties");
        fs::write(&lobby_path, "server-port=25565\n").unwrap();
        fs::write(&survival_path, "valid=true\ninvalid-line\n").unwrap();

        let error = configure(&app, &registry, "velocity", 25577, &["lobby", "survival"])
            .await
            .unwrap_err();

        assert_eq!(error.code, CoreErrorCode::PropertiesMalformed);
        assert!(error.message.contains("survival"));
        assert_eq!(
            fs::read_to_string(&lobby_path).unwrap(),
            "server-port=25565\n"
        );
        assert_eq!(
            fs::read_to_string(&survival_path).unwrap(),
            "valid=true\ninvalid-line\n"
        );
        assert_eq!(port_of(&registry, "lobby"), JsonNumber::from(25565));
        assert_no_staging_leftovers(&servers_dir(&directory).join("lobby"));
        assert_no_staging_leftovers(&servers_dir(&directory).join("survival"));
    }

    #[tokio::test]
    async fn a_registry_failure_restores_every_replaced_file() {
        let (directory, registry) =
            registered_fixture(&[("lobby", "Paper"), ("survival", "Paper")]);
        let app = app_dir(&directory);
        let lobby_path = servers_dir(&directory).join("lobby/server.properties");
        let survival_path = servers_dir(&directory).join("survival/server.properties");
        fs::write(&lobby_path, "server-port=25565\n").unwrap();
        fs::write(&survival_path, "server-port=25565\n").unwrap();
        // Both files are installed before the registry is written, so this
        // failure exercises the full rollback.
        let connection = rusqlite::Connection::open(app.join("server-registry.sqlite3"))
            .expect("registry database should open");
        connection
            .execute_batch(
                "CREATE TRIGGER reject_server_profile_update BEFORE UPDATE ON server_registry_entries BEGIN SELECT RAISE(FAIL, 'test failure'); END;",
            )
            .expect("failure trigger should be created");

        let error = configure(&app, &registry, "velocity", 25577, &["lobby", "survival"])
            .await
            .unwrap_err();

        assert_eq!(error.code, CoreErrorCode::ServerOperationFailed);
        assert!(error.message.contains("lobby"));
        assert!(error.message.contains("survival"));
        assert_eq!(
            fs::read_to_string(&lobby_path).unwrap(),
            "server-port=25565\n"
        );
        assert_eq!(
            fs::read_to_string(&survival_path).unwrap(),
            "server-port=25565\n"
        );
        assert_eq!(port_of(&registry, "lobby"), JsonNumber::from(25565));
        assert_eq!(port_of(&registry, "survival"), JsonNumber::from(25565));
        assert_no_staging_leftovers(&servers_dir(&directory).join("lobby"));
        assert_no_staging_leftovers(&servers_dir(&directory).join("survival"));
    }

    #[cfg(unix)]
    #[tokio::test]
    async fn a_symlinked_properties_file_is_rejected_without_touching_its_target() {
        use std::os::unix::fs::symlink;

        let (directory, registry) = registered_fixture(&[("lobby", "Paper")]);
        let external = directory.path().join("outside.properties");
        fs::write(&external, "server-port=25565\n").unwrap();
        symlink(
            &external,
            servers_dir(&directory).join("lobby/server.properties"),
        )
        .unwrap();

        let error = configure(
            &app_dir(&directory),
            &registry,
            "velocity",
            25577,
            &["lobby"],
        )
        .await
        .unwrap_err();

        // The managed-path check refuses the link before the file is read.
        assert_eq!(error.code, CoreErrorCode::PropertiesIo);
        assert!(error.message.contains("lobby"));
        assert_eq!(
            fs::read_to_string(&external).unwrap(),
            "server-port=25565\n"
        );
    }
}
