use std::fs::{self, File};
use std::io::{BufReader, Read, Seek, SeekFrom};
use std::path::Path;

use serde_json::Value;
use zip::ZipArchive;

use super::{load_server, normalized_server_id, UpgradeError, UpgradeErrorKind};
use crate::launch_jar::launch_jar;
use crate::managed_path::{
    is_link_or_reparse_point, resolve_managed_request, ManagedPathRequest, ManagedRoot,
};
use crate::operations::{OperationGuard, OperationKind, ServerOperationManager};
use crate::registry::{MinecraftServer, ServerRegistry};
use crate::server_jar::MAX_JAR_BYTES;

const MAX_METADATA_BYTES: u64 = 64 * 1024;
const MAX_ARCHIVE_READ_BYTES: u64 = 16 * 1024 * 1024;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct VersionStatus {
    pub registered_version: String,
    pub detected_version: Option<String>,
    pub mismatch: bool,
}

/// Reads version metadata from a registered server's launcher archive.
pub fn detected_version(server: &MinecraftServer) -> Option<String> {
    let directory = Path::new(&server.path);
    detect_at(&directory.join(launch_jar(server, directory)))
}

pub(super) fn detect_at(path: &Path) -> Option<String> {
    let metadata = fs::symlink_metadata(path).ok()?;
    if is_link_or_reparse_point(&metadata) || !metadata.is_file() || metadata.len() > MAX_JAR_BYTES
    {
        return None;
    }
    let file = File::open(path).ok()?;
    let mut jar = ZipArchive::new(ReadBudget {
        reader: BufReader::new(file),
        remaining: MAX_ARCHIVE_READ_BYTES,
    })
    .ok()?;
    if let Some(version) = read_entry(&mut jar, "version.json")
        .and_then(|json| serde_json::from_str::<Value>(&json).ok())
        .and_then(|json| {
            ["inheritsFrom", "id", "name"]
                .into_iter()
                .filter_map(|field| json[field].as_str())
                .find_map(valid_version)
        })
    {
        return Some(version);
    }
    if let Some(list) = read_entry(&mut jar, "META-INF/versions.list") {
        let mut lines = list.lines().filter(|line| !line.trim().is_empty());
        if let Some(line) = lines.next().filter(|_| lines.next().is_none()) {
            if let Some((_, entry)) = line.split_once('\t') {
                if let Some((id, _path)) = entry.split_once('\t') {
                    if let Some(version) = valid_version(id) {
                        return Some(version);
                    }
                }
            }
        }
    }
    // Mod loaders can ship a launcher without any Minecraft version metadata.
    read_entry(&mut jar, "install_profile.json")
        .and_then(|json| serde_json::from_str::<Value>(&json).ok())
        .and_then(|json| valid_version(json["minecraft"].as_str()?))
        .or_else(|| {
            read_entry(&mut jar, "META-INF/MANIFEST.MF")?
                .lines()
                .take_while(|line| !line.is_empty())
                .find_map(|line| {
                    let (key, value) = line.split_once(':')?;
                    key.eq_ignore_ascii_case("Minecraft-Version")
                        .then(|| valid_version(value.trim()))
                        .flatten()
                })
        })
}

fn valid_version(value: &str) -> Option<String> {
    let value = value.trim();
    (value.len() <= 128
        && value
            .bytes()
            .next()
            .is_some_and(|byte| byte.is_ascii_digit())
        && value
            .bytes()
            .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'.' | b'-' | b'_')))
    .then(|| value.to_owned())
}

fn read_entry(jar: &mut ZipArchive<ReadBudget>, name: &str) -> Option<String> {
    let entry = jar.by_name(name).ok()?;
    if !entry.is_file() || entry.size().max(entry.compressed_size()) > MAX_METADATA_BYTES {
        return None;
    }
    let mut text = String::new();
    let read = entry
        .take(MAX_METADATA_BYTES + 1)
        .read_to_string(&mut text)
        .ok()?;
    (read as u64 <= MAX_METADATA_BYTES).then_some(text)
}

struct ReadBudget {
    reader: BufReader<File>,
    remaining: u64,
}

impl Read for ReadBudget {
    fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
        let limit = buf.len().min(self.remaining as usize);
        if limit == 0 && !buf.is_empty() {
            return Err(std::io::Error::other(
                "Server jar metadata read budget exceeded",
            ));
        }
        let read = self.reader.read(&mut buf[..limit])?;
        self.remaining -= read as u64;
        Ok(read)
    }
}

impl Seek for ReadBudget {
    fn seek(&mut self, pos: SeekFrom) -> std::io::Result<u64> {
        self.reader.seek(pos)
    }
}

pub async fn version_status(
    data_dir: &Path,
    registry: &ServerRegistry,
    server_id: &str,
) -> Result<VersionStatus, UpgradeError> {
    version_status_inner(data_dir, registry, &normalized_server_id(server_id)?, None).await
}

pub async fn sync_version_from_jar(
    data_dir: &Path,
    registry: &ServerRegistry,
    operations: &ServerOperationManager,
    server_id: &str,
) -> Result<VersionStatus, UpgradeError> {
    let server_id = normalized_server_id(server_id)?;
    let operation = operations
        .acquire(&server_id, OperationKind::ArtifactInstall)
        .await
        .map_err(|error| UpgradeError::new(UpgradeErrorKind::InvalidRequest, error))?;
    version_status_inner(data_dir, registry, &server_id, Some(operation)).await
}

async fn version_status_inner(
    data_dir: &Path,
    registry: &ServerRegistry,
    server_id: &str,
    operation: Option<OperationGuard>,
) -> Result<VersionStatus, UpgradeError> {
    let mut server = load_server(registry, server_id).await?;
    let registry = registry.clone();
    let data_dir = data_dir.to_owned();
    tokio::task::spawn_blocking(move || {
        let sync = operation.is_some();
        let _operation = operation;
        let detected_version = detect_managed(&data_dir, &server);
        if let Some(version) = detected_version
            .as_ref()
            .filter(|version| sync && **version != server.version)
        {
            server.version.clone_from(version);
            if !registry
                .update_server(&server)
                .map_err(|error| UpgradeError::new(UpgradeErrorKind::Registry, error))?
            {
                return Err(UpgradeError::new(
                    UpgradeErrorKind::NotFound,
                    "Server disappeared during version sync",
                ));
            }
        }
        Ok(VersionStatus {
            mismatch: detected_version
                .as_ref()
                .is_some_and(|version| version != &server.version),
            registered_version: server.version,
            detected_version,
        })
    })
    .await
    .map_err(|error| UpgradeError::new(UpgradeErrorKind::Registry, error.to_string()))?
}

pub(super) fn detect_managed(data_dir: &Path, server: &MinecraftServer) -> Option<String> {
    let request = |relative_path: String| ManagedPathRequest {
        root: ManagedRoot::Servers,
        server_id: Some(server.id.clone()),
        relative_path,
    };
    let directory = resolve_managed_request(data_dir, &request(String::new()), false).ok()?;
    let jar = launch_jar(server, &directory);
    detect_at(&resolve_managed_request(data_dir, &request(jar), false).ok()?)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::error::CoreErrorCode;
    use std::io::Write;
    use zip::write::SimpleFileOptions;

    fn managed(id: &str) -> MinecraftServer {
        serde_json::from_value(serde_json::json!({
            "id": id, "name": "Detection fixture", "version": "1.20.4", "software": "Paper",
            "port": 25565, "memory": 2048, "path": ""
        }))
        .unwrap()
    }

    struct Fixture {
        _directory: tempfile::TempDir,
        data_dir: std::path::PathBuf,
        server_dir: std::path::PathBuf,
        registry: ServerRegistry,
    }

    impl Fixture {
        fn new() -> Self {
            let directory = tempfile::tempdir().unwrap();
            let data_dir = directory.path().canonicalize().unwrap();
            let server_dir = data_dir.join("servers").join("server-id");
            fs::create_dir_all(&server_dir).unwrap();
            fs::write(
                data_dir.join("servers.json"),
                serde_json::to_vec(&serde_json::json!({
                    "servers": [{
                        "id": "server-id",
                        "name": "Detection fixture",
                        "version": "1.20.4",
                        "software": "Paper",
                        "port": 25565,
                        "memory": 2048,
                        "path": server_dir.to_string_lossy()
                    }]
                }))
                .unwrap(),
            )
            .unwrap();
            let registry = ServerRegistry::open(&data_dir).unwrap();
            Self {
                _directory: directory,
                data_dir,
                server_dir,
                registry,
            }
        }

        fn jar_path(&self) -> std::path::PathBuf {
            self.server_dir.join("server.jar")
        }

        fn write_jar(&self, entries: &[(&str, &[u8])]) {
            write_jar(&self.jar_path(), entries);
        }
    }

    fn write_jar(path: &Path, entries: &[(&str, &[u8])]) {
        let mut jar = zip::ZipWriter::new(File::create(path).unwrap());
        for (name, contents) in entries {
            jar.start_file(*name, SimpleFileOptions::default()).unwrap();
            jar.write_all(contents).unwrap();
        }
        jar.finish().unwrap();
    }

    #[test]
    fn detects_version_json_fields_in_priority_order() {
        let fixture = Fixture::new();
        fixture.write_jar(&[(
            "version.json",
            br#"{"inheritsFrom":"1.18.2","id":"26.1.1","name":"1.21.4"}"#,
        )]);
        assert_eq!(detect_at(&fixture.jar_path()).as_deref(), Some("1.18.2"));

        fixture.write_jar(&[(
            "version.json",
            br#"{"inheritsFrom":"invalid/version","id":"26.1.1","name":"1.21.4"}"#,
        )]);

        assert_eq!(detect_at(&fixture.jar_path()).as_deref(), Some("26.1.1"));

        fixture.write_jar(&[(
            "version.json",
            br#"{"inheritsFrom":"invalid/version","id":"1.21.4","name":"1.20.6"}"#,
        )]);
        assert_eq!(detect_at(&fixture.jar_path()).as_deref(), Some("1.21.4"));

        fixture.write_jar(&[(
            "version.json",
            br#"{"inheritsFrom":"invalid/version","id":"invalid/version","name":"1.20.6"}"#,
        )]);
        assert_eq!(detect_at(&fixture.jar_path()).as_deref(), Some("1.20.6"));
    }

    #[test]
    fn detects_versions_list_only_when_it_has_one_valid_entry() {
        let fixture = Fixture::new();
        fixture.write_jar(&[(
            "META-INF/versions.list",
            b"hash\t1.21.4\t1.21.4/server.jar\n\n",
        )]);
        assert_eq!(detect_at(&fixture.jar_path()).as_deref(), Some("1.21.4"));

        fixture.write_jar(&[(
            "META-INF/versions.list",
            b"hash\t1.21.4\t1.21.4/server.jar\nhash\t1.20.6\t1.20.6/server.jar\n",
        )]);
        assert_eq!(detect_at(&fixture.jar_path()), None);

        fixture.write_jar(&[(
            "META-INF/versions.list",
            b"hash\t../1.21.4\t1.21.4/server.jar\n",
        )]);
        assert_eq!(detect_at(&fixture.jar_path()), None);
    }

    #[test]
    fn detects_install_profile_and_manifest_fallbacks() {
        let fixture = Fixture::new();
        fixture.write_jar(&[("install_profile.json", br#"{"minecraft":"1.20.6"}"#)]);
        assert_eq!(detect_at(&fixture.jar_path()).as_deref(), Some("1.20.6"));

        fixture.write_jar(&[(
            "META-INF/MANIFEST.MF",
            b"Manifest-Version: 1.0\nMinecraft-Version: 1.19.4\n",
        )]);
        assert_eq!(detect_at(&fixture.jar_path()).as_deref(), Some("1.19.4"));

        fixture.write_jar(&[(
            "META-INF/MANIFEST.MF",
            b"manifest-version: 1.0\nminecraft-version:  1.19.4  \n",
        )]);
        assert_eq!(detect_at(&fixture.jar_path()).as_deref(), Some("1.19.4"));

        fixture.write_jar(&[(
            "META-INF/MANIFEST.MF",
            b"Manifest-Version: 1.0\n\nMinecraft-Version: 1.19.4\n",
        )]);
        assert_eq!(detect_at(&fixture.jar_path()), None);
    }

    #[test]
    fn metadata_sources_are_checked_in_documented_priority_order() {
        let fixture = Fixture::new();
        fixture.write_jar(&[
            ("version.json", br#"{"id":"1.20.4"}"#),
            (
                "META-INF/versions.list",
                b"hash\t1.21.4\t1.21.4/server.jar\n",
            ),
            ("install_profile.json", br#"{"minecraft":"1.22.0"}"#),
            ("META-INF/MANIFEST.MF", b"Minecraft-Version: 1.23.0\n"),
        ]);

        assert_eq!(detect_at(&fixture.jar_path()).as_deref(), Some("1.20.4"));

        fixture.write_jar(&[
            ("version.json", b"not json"),
            (
                "META-INF/versions.list",
                b"hash\t1.21.4\t1.21.4/server.jar\n",
            ),
            ("install_profile.json", br#"{"minecraft":"1.22.0"}"#),
            ("META-INF/MANIFEST.MF", b"Minecraft-Version: 1.23.0\n"),
        ]);
        assert_eq!(detect_at(&fixture.jar_path()).as_deref(), Some("1.21.4"));
    }

    #[test]
    fn valid_version_enforces_character_and_length_boundaries() {
        let maximum = format!("1{}", "a".repeat(127));
        let too_long = format!("1{}", "a".repeat(128));

        assert_eq!(valid_version(&maximum).as_deref(), Some(maximum.as_str()));
        assert_eq!(valid_version(&too_long), None);
        assert_eq!(valid_version("1.21.4-rc1+build"), None);
        assert_eq!(valid_version("1.21.4"), Some("1.21.4".to_owned()));
        assert_eq!(valid_version("  1.21.4  "), Some("1.21.4".to_owned()));
        assert_eq!(valid_version(""), None);
        assert_eq!(valid_version("v1.21.4"), None);
        assert_eq!(valid_version("../1.21.4"), None);
        assert_eq!(valid_version("１.２１.４"), None);
    }

    #[test]
    fn metadata_size_boundary_accepts_limit_and_rejects_one_byte_over() {
        let fixture = Fixture::new();
        let valid_json = format!(
            "{{\"id\":\"1.21.4\"}}{}",
            " ".repeat(MAX_METADATA_BYTES as usize - br#"{"id":"1.21.4"}"#.len())
        );
        assert_eq!(valid_json.len() as u64, MAX_METADATA_BYTES);
        fixture.write_jar(&[("version.json", valid_json.as_bytes())]);
        assert_eq!(detect_at(&fixture.jar_path()).as_deref(), Some("1.21.4"));

        let oversized_json = format!("{valid_json} ");
        fixture.write_jar(&[("version.json", oversized_json.as_bytes())]);
        assert_eq!(detect_at(&fixture.jar_path()), None);
    }

    #[test]
    fn malformed_or_non_file_archives_are_ignored() {
        let fixture = Fixture::new();
        let path = fixture.jar_path();
        assert_eq!(detect_at(&path), None);

        fs::write(&path, b"not a zip archive").unwrap();
        assert_eq!(detect_at(&path), None);

        fs::remove_file(&path).unwrap();
        fs::create_dir(&path).unwrap();
        assert_eq!(detect_at(&path), None);

        fs::remove_dir(&path).unwrap();
        fs::write(&path, vec![0; MAX_METADATA_BYTES as usize + 1]).unwrap();
        assert_eq!(detect_at(&path), None);
    }

    #[test]
    fn jar_file_size_limit_rejects_oversized_files_before_parsing() {
        let fixture = Fixture::new();
        let path = fixture.jar_path();
        File::create(&path)
            .unwrap()
            .set_len(MAX_JAR_BYTES + 1)
            .unwrap();

        assert_eq!(detect_at(&path), None);
    }

    #[test]
    fn read_budget_cannot_be_exceeded_by_reading_or_seeking() {
        let directory = tempfile::tempdir().unwrap();
        let path = directory.path().join("bytes.bin");
        fs::write(&path, b"abcdef").unwrap();
        let mut budget = ReadBudget {
            reader: BufReader::new(File::open(path).unwrap()),
            remaining: 3,
        };
        let mut bytes = [0; 4];

        assert_eq!(budget.read(&mut bytes).unwrap(), 3);
        assert_eq!(budget.seek(SeekFrom::Start(0)).unwrap(), 0);
        assert_eq!(
            budget.read(&mut bytes).unwrap_err().kind(),
            std::io::ErrorKind::Other
        );
    }

    #[test]
    fn an_imported_server_is_read_from_its_own_jar() {
        let fixture = Fixture::new();
        write_jar(
            &fixture.server_dir.join("paper-custom.jar"),
            &[("version.json", br#"{"id":"1.21.4"}"#)],
        );
        let mut server = managed("server-id");
        crate::launch_jar::record_launch_jar(&mut server, "paper-custom.jar".into());
        assert_eq!(
            detect_managed(&fixture.data_dir, &server).as_deref(),
            Some("1.21.4")
        );
    }

    #[test]
    fn detect_managed_rejects_unsafe_ids_and_non_managed_files() {
        let fixture = Fixture::new();
        fixture.write_jar(&[("version.json", br#"{"id":"1.21.4"}"#)]);

        assert_eq!(
            detect_managed(&fixture.data_dir, &managed("server-id")).as_deref(),
            Some("1.21.4")
        );
        for unsafe_id in ["../outside", "server-id/child", "..", "server:id"] {
            assert_eq!(
                detect_managed(&fixture.data_dir, &managed(unsafe_id)),
                None,
                "{unsafe_id}"
            );
        }

        fs::remove_file(fixture.jar_path()).unwrap();
        assert_eq!(
            detect_managed(&fixture.data_dir, &managed("server-id")),
            None
        );
    }

    #[cfg(unix)]
    #[test]
    fn detect_managed_rejects_symlinked_server_directories_and_jars() {
        use std::os::unix::fs::symlink;

        let fixture = Fixture::new();
        let outside = fixture.data_dir.join("outside");
        fs::create_dir_all(&outside).unwrap();
        write_jar(
            &outside.join("server.jar"),
            &[("version.json", br#"{"id":"1.21.4"}"#)],
        );
        fs::remove_dir_all(fixture.server_dir.parent().unwrap()).unwrap();
        symlink(&outside, fixture.server_dir.parent().unwrap()).unwrap();
        assert_eq!(
            detect_managed(&fixture.data_dir, &managed("server-id")),
            None
        );

        fs::remove_file(fixture.server_dir.parent().unwrap()).unwrap();
        fs::create_dir_all(fixture.server_dir.parent().unwrap()).unwrap();
        fs::create_dir(&fixture.server_dir).unwrap();
        symlink(outside.join("server.jar"), fixture.jar_path()).unwrap();
        assert_eq!(
            detect_managed(&fixture.data_dir, &managed("server-id")),
            None
        );
    }

    #[tokio::test]
    async fn version_status_returns_stable_codes_for_invalid_missing_and_unreadable_registry() {
        let fixture = Fixture::new();

        let invalid = version_status(&fixture.data_dir, &fixture.registry, "../bad")
            .await
            .unwrap_err();
        assert_eq!(invalid.kind, UpgradeErrorKind::InvalidRequest);
        assert_eq!(invalid.code(), CoreErrorCode::ServerJarInvalidRequest);

        let missing = version_status(&fixture.data_dir, &fixture.registry, "missing")
            .await
            .unwrap_err();
        assert_eq!(missing.kind, UpgradeErrorKind::NotFound);
        assert_eq!(missing.code(), CoreErrorCode::ServerNotFound);

        rusqlite::Connection::open(fixture.data_dir.join("server-registry.sqlite3"))
            .unwrap()
            .execute(
                "UPDATE server_registry_entries SET payload = ?1",
                ["not valid json"],
            )
            .unwrap();
        let unreadable = version_status(&fixture.data_dir, &fixture.registry, "server-id")
            .await
            .unwrap_err();
        assert_eq!(unreadable.kind, UpgradeErrorKind::Registry);
        assert_eq!(unreadable.code(), CoreErrorCode::RegistryReadFailed);
    }

    #[tokio::test]
    async fn sync_version_rejects_invalid_ids_before_acquiring_an_operation() {
        let fixture = Fixture::new();
        let error = sync_version_from_jar(
            &fixture.data_dir,
            &fixture.registry,
            &ServerOperationManager::default(),
            "../bad",
        )
        .await
        .unwrap_err();

        assert_eq!(error.kind, UpgradeErrorKind::InvalidRequest);
        assert_eq!(error.code(), CoreErrorCode::ServerJarInvalidRequest);
    }

    #[tokio::test]
    async fn sync_version_propagates_registry_update_failures() {
        let fixture = Fixture::new();
        fixture.write_jar(&[("version.json", br#"{"id":"1.21.4"}"#)]);
        rusqlite::Connection::open(fixture.data_dir.join("server-registry.sqlite3"))
            .unwrap()
            .execute_batch(
                "CREATE TRIGGER reject_server_update
                 BEFORE UPDATE ON server_registry_entries
                 BEGIN SELECT RAISE(ABORT, 'blocked for test'); END;",
            )
            .unwrap();

        let error = sync_version_from_jar(
            &fixture.data_dir,
            &fixture.registry,
            &ServerOperationManager::default(),
            "server-id",
        )
        .await
        .unwrap_err();

        assert_eq!(error.kind, UpgradeErrorKind::Registry);
        assert_eq!(error.code(), CoreErrorCode::RegistryReadFailed);
        assert_eq!(fixture.registry.get_servers().unwrap()[0].version, "1.20.4");
    }
}
