//! Verified download of the ngrok binary into `<data>/ngrok` (ADR-004).
//!
//! The release index comes from ngrok over HTTPS and names the archive URL and
//! its SHA-256 for this platform. The archive URL must be HTTPS on an approved
//! host. The archive is downloaded through [`download::download_to_destination`],
//! which checks the digest before anything is extracted. The extracted binary is
//! staged next to the destination and swapped in with a rollback copy, so a
//! failed update keeps the binary that was there before.

use std::collections::HashSet;
use std::fs::File;
use std::io::{Read, Write};
use std::path::{Component, Path, PathBuf};
use std::time::Duration;

use reqwest::Url;
use uuid::Uuid;

use super::{binary_file_name, managed_dir, validate_binary};
use crate::download::{
    self, percent, read_limited_response_body, send_request_with_timeout, DownloadError,
    DownloadErrorKind, DownloadOptions, ExpectedChecksum,
};
use crate::error::{CoreError, CoreErrorCode};
use crate::managed_path::is_link_or_reparse_point;

/// ngrok's stable release index. Production installs always read it from here.
pub(crate) const INDEX_URL: &str = "https://dl.equinox.io/ngrok/ngrok-v3/stable/archive";
/// Hosts an archive URL may use, including every redirect.
const ARCHIVE_HOSTS: &[&str] = &["bin.equinox.io"];
const CONNECT_TIMEOUT: Duration = Duration::from_secs(20);
const RESPONSE_HEADERS_TIMEOUT: Duration = Duration::from_secs(30);
const METADATA_REQUEST_TIMEOUT: Duration = Duration::from_secs(90);
const MAX_METADATA_BYTES: u64 = 4 * 1024 * 1024;
const MAX_ENTRY_NAME_BYTES: usize = 255;
const MAX_ENTRY_DEPTH: usize = 32;
const MAX_COMPRESSION_RATIO: u64 = 100;
const COPY_BUFFER_SIZE: usize = 64 * 1024;

/// Size and count limits for one archive install.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct Limits {
    /// Largest archive that may be downloaded.
    pub max_archive_bytes: u64,
    /// Most entries an archive may hold.
    pub max_entries: usize,
    /// Most bytes the archive may expand to.
    pub max_extracted_bytes: u64,
}

pub(crate) const PRODUCTION_LIMITS: Limits = Limits {
    max_archive_bytes: 100 * 1024 * 1024,
    max_entries: 32,
    max_extracted_bytes: 200 * 1024 * 1024,
};

/// Where an install reads its index from and which archive hosts it accepts.
#[derive(Clone, Debug)]
pub(crate) struct InstallSource {
    pub index_url: String,
    /// True in production: the archive must be HTTPS on [`ARCHIVE_HOSTS`].
    pub enforce_archive_policy: bool,
    pub limits: Limits,
}

impl InstallSource {
    pub(crate) fn equinox() -> Self {
        Self {
            index_url: INDEX_URL.to_string(),
            enforce_archive_policy: true,
            limits: PRODUCTION_LIMITS,
        }
    }
}

/// Installs the ngrok binary under `data_dir/ngrok`, reporting whole-number
/// download percentages through `progress`. Returns the verified binary path.
pub(crate) async fn install_binary<F>(
    data_dir: &Path,
    source: &InstallSource,
    progress: F,
) -> Result<PathBuf, CoreError>
where
    F: FnMut(u32) + Send,
{
    let managed = managed_dir(data_dir);
    prepare_managed_dir(&managed).await?;
    let root = tokio::fs::canonicalize(&managed).await.map_err(|error| {
        install_failed(format!("Failed to resolve managed ngrok root: {error}"))
    })?;

    let client = metadata_client()?;
    let (archive_url, checksum) = resolve_archive(&client, &source.index_url).await?;
    let url = if source.enforce_archive_policy {
        validate_archive_url(&archive_url)?
    } else {
        Url::parse(archive_url.trim()).map_err(|_| rejected("ngrok download URL is invalid."))?
    };
    install_archive(&url, &checksum, &root, source, progress).await
}

/// Downloads, verifies, extracts and swaps in the binary from `url`.
/// `root` must be the canonical managed folder.
async fn install_archive<F>(
    url: &Url,
    checksum: &str,
    root: &Path,
    source: &InstallSource,
    mut progress: F,
) -> Result<PathBuf, CoreError>
where
    F: FnMut(u32) + Send,
{
    let archive_path = root.join(format!(".ngrok-archive-{}.part", Uuid::new_v4()));
    // Removes the archive on every failure path; a successful extraction removes it too.
    let _archive_guard = TempFileGuard::new(archive_path.clone());
    let options = DownloadOptions {
        expected_size: None,
        allowed_hosts: source.enforce_archive_policy.then_some(ARCHIVE_HOSTS),
        cancel: None,
    };
    download::download_to_destination(
        url,
        archive_path.clone(),
        root,
        Some(ExpectedChecksum::sha256(checksum)),
        source.limits.max_archive_bytes,
        options,
        |downloaded, total| {
            if let Some(value) = percent(downloaded, total) {
                progress(value);
            }
        },
    )
    .await
    .map_err(download_error)?;

    let staging = root.join(format!(".staging-{}", Uuid::new_v4()));
    tokio::fs::create_dir(&staging).await.map_err(|error| {
        install_failed(format!("Failed to create ngrok staging directory: {error}"))
    })?;
    // Removes the staging folder on every path, including after a successful swap.
    let _staging_guard = TempDirGuard::new(staging.clone());

    let archive = archive_path.clone();
    let destination = staging.clone();
    let limits = source.limits;
    tokio::task::spawn_blocking(move || extract_archive(&archive, &destination, &limits))
        .await
        .map_err(|error| install_failed(format!("ngrok extraction task failed: {error}")))??;
    let _ = tokio::fs::remove_file(&archive_path).await;

    let staged_binary = staging.join(binary_file_name());
    if !staged_binary.is_file() {
        return Err(archive_invalid(
            "ngrok archive does not contain the ngrok program.",
        ));
    }
    make_executable(&staged_binary)?;
    let destination = root.join(binary_file_name());
    swap_in_binary(&staged_binary, &destination, root)?;
    validate_binary(&destination, root)
}

fn download_error(error: DownloadError) -> CoreError {
    let code = match error.kind {
        DownloadErrorKind::Policy => CoreErrorCode::NgrokDownloadRejected,
        DownloadErrorKind::Network => CoreErrorCode::DownloadNetworkFailed,
        DownloadErrorKind::ChecksumMismatch => CoreErrorCode::DownloadChecksumMismatch,
        DownloadErrorKind::TooLarge => CoreErrorCode::DownloadTooLarge,
        DownloadErrorKind::Cancelled => CoreErrorCode::OperationCancelled,
        DownloadErrorKind::Io => CoreErrorCode::NgrokInstallFailed,
    };
    CoreError::new(code, error.message)
}

fn install_failed(message: impl Into<String>) -> CoreError {
    CoreError::new(CoreErrorCode::NgrokInstallFailed, message)
}

fn archive_invalid(message: impl Into<String>) -> CoreError {
    CoreError::new(CoreErrorCode::NgrokArchiveInvalid, message)
}

fn rejected(message: impl Into<String>) -> CoreError {
    CoreError::new(CoreErrorCode::NgrokDownloadRejected, message)
}

pub(super) fn platform() -> Option<&'static str> {
    match (std::env::consts::OS, std::env::consts::ARCH) {
        ("macos", "aarch64") => Some("darwin-arm64"),
        ("macos", "x86_64") => Some("darwin-amd64"),
        ("windows", "x86_64") => Some("windows-amd64"),
        ("windows", "aarch64") => Some("windows-arm64"),
        ("linux", "x86_64") => Some("linux-amd64"),
        ("linux", "aarch64") => Some("linux-arm64"),
        _ => None,
    }
}

async fn prepare_managed_dir(managed: &Path) -> Result<(), CoreError> {
    if let Ok(metadata) = std::fs::symlink_metadata(managed) {
        if is_link_or_reparse_point(&metadata) || !metadata.is_dir() {
            return Err(install_failed(
                "Managed ngrok directory is not a real directory",
            ));
        }
    }
    tokio::fs::create_dir_all(managed)
        .await
        .map_err(|error| install_failed(format!("Failed to create directory: {error}")))
}

fn metadata_client() -> Result<reqwest::Client, CoreError> {
    reqwest::Client::builder()
        .connect_timeout(CONNECT_TIMEOUT)
        .timeout(METADATA_REQUEST_TIMEOUT)
        .redirect(reqwest::redirect::Policy::none())
        .user_agent(download::user_agent())
        .build()
        .map_err(|error| {
            CoreError::new(
                CoreErrorCode::DownloadNetworkFailed,
                format!("Failed to create ngrok download client: {error}"),
            )
        })
}

/// Reads the index and returns the archive URL and SHA-256 for this platform.
async fn resolve_archive(
    client: &reqwest::Client,
    index_url: &str,
) -> Result<(String, String), CoreError> {
    let platform = platform().ok_or_else(|| {
        CoreError::new(
            CoreErrorCode::DownloadUnavailable,
            "ngrok has no download for this operating system or CPU.",
        )
    })?;
    let response = send_request_with_timeout(
        client.get(index_url),
        RESPONSE_HEADERS_TIMEOUT,
        "Failed to resolve ngrok artifact metadata",
    )
    .await
    .map_err(|error| CoreError::new(CoreErrorCode::DownloadNetworkFailed, error))?;
    if !response.status().is_success() {
        return Err(CoreError::new(
            CoreErrorCode::DownloadNetworkFailed,
            format!(
                "ngrok metadata request failed with HTTP {}",
                response.status()
            ),
        ));
    }
    let body = read_limited_response_body(response, MAX_METADATA_BYTES, "ngrok artifact metadata")
        .await
        .map_err(|error| CoreError::new(CoreErrorCode::DownloadNetworkFailed, error))?;
    let body = String::from_utf8(body).map_err(|_| {
        CoreError::new(
            CoreErrorCode::DownloadUnavailable,
            "ngrok artifact metadata is not valid UTF-8.",
        )
    })?;
    parse_archive_index(&body, platform)
}

/// Finds the archive link for `platform` and the SHA-256 published next to it.
/// The platform names this crate can download for (see [`platform`]).
pub(crate) fn parse_archive_index(
    body: &str,
    platform: &str,
) -> Result<(String, String), CoreError> {
    let unavailable = |message: &str| CoreError::new(CoreErrorCode::DownloadUnavailable, message);
    let suffix = format!("-{platform}.zip");
    let mut cursor = 0;
    while let Some(relative_start) = body[cursor..].find("href=\"") {
        let href_start = cursor + relative_start + "href=\"".len();
        let Some(relative_end) = body[href_start..].find('"') else {
            break;
        };
        let href_end = href_start + relative_end;
        let href = &body[href_start..href_end];
        if href.ends_with(&suffix) {
            let hash_marker = "value=\"";
            let rest = &body[href_end..];
            let entry = &rest[..rest.find("href=\"").unwrap_or(rest.len())];
            let hash_start = entry
                .find(hash_marker)
                .map(|offset| offset + hash_marker.len())
                .ok_or_else(|| unavailable("ngrok provider did not supply a SHA-256 checksum"))?;
            let hash_end = entry[hash_start..]
                .find('"')
                .map(|offset| hash_start + offset)
                .ok_or_else(|| {
                    unavailable("ngrok provider returned malformed checksum metadata")
                })?;
            let checksum = &entry[hash_start..hash_end];
            if checksum.len() != 64 || !checksum.bytes().all(|byte| byte.is_ascii_hexdigit()) {
                return Err(unavailable(
                    "ngrok provider returned an invalid SHA-256 checksum",
                ));
            }
            return Ok((href.to_string(), checksum.to_ascii_lowercase()));
        }
        cursor = href_end;
    }
    Err(unavailable(
        "ngrok provider did not publish a checksum for this platform",
    ))
}

/// The archive policy: HTTPS, a host name (not an IP address), no userinfo,
/// port or fragment, and a host in [`ARCHIVE_HOSTS`].
pub(crate) fn validate_archive_url(url: &str) -> Result<Url, CoreError> {
    let parsed = Url::parse(url.trim()).map_err(|_| rejected("ngrok download URL is invalid."))?;
    let host = parsed
        .host_str()
        .ok_or_else(|| rejected("ngrok download URL host is missing."))?;
    let approved = ARCHIVE_HOSTS
        .iter()
        .any(|allowed| host.eq_ignore_ascii_case(allowed));
    if parsed.scheme() != "https"
        || !parsed.username().is_empty()
        || parsed.password().is_some()
        || parsed.port().is_some()
        || parsed.fragment().is_some()
        || host.parse::<std::net::IpAddr>().is_ok()
        || !approved
    {
        return Err(rejected("ngrok download URL is not an approved HTTPS URL."));
    }
    Ok(parsed)
}

/// Makes a zip entry name safe to join below the staging folder.
fn safe_entry_name(name: &str) -> Result<PathBuf, CoreError> {
    let normalized = name.trim_end_matches('/');
    if normalized.is_empty()
        || normalized.len() > MAX_ENTRY_NAME_BYTES
        || normalized.contains('\\')
        || normalized.contains('\0')
        || normalized.contains(':')
    {
        return Err(archive_invalid(
            "ngrok archive contains an unsafe entry name",
        ));
    }
    let path = Path::new(normalized);
    let mut depth = 0;
    for component in path.components() {
        let Component::Normal(component) = component else {
            return Err(archive_invalid(
                "ngrok archive entry must be a strict relative path",
            ));
        };
        if component.to_string_lossy().len() > MAX_ENTRY_NAME_BYTES {
            return Err(archive_invalid("ngrok archive entry component is too long"));
        }
        depth += 1;
    }
    if depth == 0 || depth > MAX_ENTRY_DEPTH {
        return Err(archive_invalid(
            "ngrok archive entry depth exceeds the limit",
        ));
    }
    Ok(path.to_path_buf())
}

fn ensure_directory(root: &Path, relative: Option<&Path>) -> Result<PathBuf, CoreError> {
    let root_metadata = std::fs::symlink_metadata(root)
        .map_err(|error| install_failed(format!("Failed to inspect ngrok destination: {error}")))?;
    if is_link_or_reparse_point(&root_metadata) || !root_metadata.is_dir() {
        return Err(install_failed(
            "ngrok destination root must be a real directory",
        ));
    }
    let mut current = root.to_path_buf();
    if let Some(relative) = relative {
        for component in relative.components() {
            let Component::Normal(component) = component else {
                return Err(install_failed("ngrok destination path is not relative"));
            };
            current.push(component);
            match std::fs::symlink_metadata(&current) {
                Ok(metadata) if is_link_or_reparse_point(&metadata) => {
                    return Err(install_failed(
                        "ngrok destination contains a symbolic link or reparse point",
                    ));
                }
                Ok(metadata) if !metadata.is_dir() => {
                    return Err(install_failed(
                        "ngrok destination component is not a directory",
                    ));
                }
                Ok(_) => {}
                Err(error) if error.kind() == std::io::ErrorKind::NotFound => {
                    std::fs::create_dir(&current).map_err(|error| {
                        install_failed(format!("Failed to create ngrok destination: {error}"))
                    })?;
                }
                Err(error) => {
                    return Err(install_failed(format!(
                        "Failed to inspect ngrok destination: {error}"
                    )));
                }
            }
        }
    }
    Ok(current)
}

fn copy_entry<R: Read, W: Write>(
    reader: &mut R,
    writer: &mut W,
    expected_size: u64,
    total: &mut u64,
    limits: &Limits,
) -> Result<(), CoreError> {
    let mut buffer = [0_u8; COPY_BUFFER_SIZE];
    let mut copied = 0_u64;
    loop {
        let read = reader.read(&mut buffer).map_err(|error| {
            archive_invalid(format!("Failed to read ngrok archive entry: {error}"))
        })?;
        if read == 0 {
            break;
        }
        copied = copied
            .checked_add(read as u64)
            .ok_or_else(|| archive_invalid("ngrok entry size overflow"))?;
        *total = total
            .checked_add(read as u64)
            .ok_or_else(|| archive_invalid("ngrok archive size overflow"))?;
        if copied > expected_size || *total > limits.max_extracted_bytes {
            return Err(archive_invalid(
                "ngrok archive expands beyond the extraction limit",
            ));
        }
        writer.write_all(&buffer[..read]).map_err(|error| {
            install_failed(format!("Failed to extract ngrok archive entry: {error}"))
        })?;
    }
    if copied != expected_size {
        return Err(archive_invalid(
            "ngrok archive entry size changed while extracting",
        ));
    }
    Ok(())
}

/// Extracts `archive` into the empty `destination`. Runs on a blocking thread.
/// Every entry is checked before any byte is written.
fn extract_archive(archive: &Path, destination: &Path, limits: &Limits) -> Result<(), CoreError> {
    let file = File::open(archive)
        .map_err(|error| install_failed(format!("Failed to open ngrok archive: {error}")))?;
    let compressed_size = file
        .metadata()
        .map_err(|error| install_failed(format!("Failed to inspect ngrok archive: {error}")))?
        .len();
    if compressed_size > limits.max_archive_bytes {
        return Err(CoreError::new(
            CoreErrorCode::DownloadTooLarge,
            "ngrok archive exceeds the download size limit.",
        ));
    }
    let mut zip = zip::ZipArchive::new(file)
        .map_err(|_| archive_invalid("ngrok archive could not be read."))?;
    if zip.len() > limits.max_entries {
        return Err(archive_invalid("ngrok archive contains too many entries."));
    }

    let mut declared_bytes = 0_u64;
    let mut paths = HashSet::with_capacity(zip.len());
    for index in 0..zip.len() {
        let entry = zip
            .by_index(index)
            .map_err(|_| archive_invalid("ngrok archive entry could not be read."))?;
        let entry_name = entry
            .name()
            .map_err(|_| archive_invalid("ngrok archive entry name is invalid."))?;
        let relative = safe_entry_name(&entry_name)?;
        if entry.is_symlink()
            || paths.iter().any(|existing: &PathBuf| {
                relative.starts_with(existing) || existing.starts_with(&relative)
            })
        {
            return Err(archive_invalid(
                "ngrok archive contains a link or colliding entry",
            ));
        }
        paths.insert(relative);
        declared_bytes = declared_bytes
            .checked_add(entry.size())
            .ok_or_else(|| archive_invalid("ngrok archive size overflow"))?;
        if declared_bytes > limits.max_extracted_bytes {
            return Err(archive_invalid(
                "ngrok archive expands beyond the extraction limit",
            ));
        }
    }
    if declared_bytes > compressed_size.saturating_mul(MAX_COMPRESSION_RATIO) {
        return Err(archive_invalid(
            "ngrok archive compression ratio exceeds the limit",
        ));
    }

    let mut extracted_bytes = 0_u64;
    for index in 0..zip.len() {
        let mut entry = zip
            .by_index(index)
            .map_err(|_| archive_invalid("ngrok archive entry could not be read."))?;
        let entry_name = entry
            .name()
            .map_err(|_| archive_invalid("ngrok archive entry name is invalid."))?;
        let relative = safe_entry_name(&entry_name)?;
        if entry.is_dir() {
            ensure_directory(destination, Some(&relative))?;
            continue;
        }
        let parent = ensure_directory(destination, relative.parent())?;
        let file_name = relative
            .file_name()
            .ok_or_else(|| archive_invalid("ngrok archive entry has no file name"))?;
        let output_path = parent.join(file_name);
        if let Ok(metadata) = std::fs::symlink_metadata(&output_path) {
            if is_link_or_reparse_point(&metadata) || metadata.is_dir() {
                return Err(archive_invalid("ngrok archive destination is unsafe"));
            }
        }
        let mut output = std::fs::OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&output_path)
            .map_err(|error| install_failed(format!("Failed to create: {error}")))?;
        let expected_size = entry.size();
        copy_entry(
            &mut entry,
            &mut output,
            expected_size,
            &mut extracted_bytes,
            limits,
        )?;
    }
    Ok(())
}

#[cfg(unix)]
fn make_executable(path: &Path) -> Result<(), CoreError> {
    use std::os::unix::fs::PermissionsExt;
    let mut permissions = std::fs::metadata(path)
        .map_err(|error| install_failed(format!("Failed to read ngrok permissions: {error}")))?
        .permissions();
    permissions.set_mode(0o755);
    std::fs::set_permissions(path, permissions).map_err(|error| {
        install_failed(format!(
            "Failed to set ngrok executable permission: {error}"
        ))
    })
}

#[cfg(not(unix))]
fn make_executable(_path: &Path) -> Result<(), CoreError> {
    Ok(())
}

/// Moves `staging` over `destination`. An existing binary is first moved aside
/// and restored if the move into place fails. Both paths must be inside
/// `managed_root`, which must be canonical.
fn swap_in_binary(
    staging: &Path,
    destination: &Path,
    managed_root: &Path,
) -> Result<(), CoreError> {
    let root = managed_root.canonicalize().map_err(|error| {
        install_failed(format!("Failed to resolve managed ngrok root: {error}"))
    })?;
    let staging = staging.canonicalize().map_err(|error| {
        install_failed(format!("Failed to resolve staged ngrok binary: {error}"))
    })?;
    if !staging.starts_with(&root) || !destination.starts_with(&root) {
        return Err(install_failed(
            "ngrok installation must remain inside managed storage",
        ));
    }
    match std::fs::symlink_metadata(destination) {
        Ok(metadata) => {
            if is_link_or_reparse_point(&metadata) || !metadata.is_file() {
                return Err(install_failed(
                    "Existing ngrok binary is not a regular file",
                ));
            }
            let name = destination
                .file_name()
                .and_then(|value| value.to_str())
                .unwrap_or("ngrok");
            let rollback =
                destination.with_file_name(format!(".{name}.rollback-{}", Uuid::new_v4()));
            std::fs::rename(destination, &rollback).map_err(|error| {
                install_failed(format!("Failed to stage existing ngrok binary: {error}"))
            })?;
            match std::fs::rename(&staging, destination) {
                Ok(()) => {
                    let _ = std::fs::remove_file(&rollback);
                    Ok(())
                }
                Err(error) => {
                    if std::fs::rename(&rollback, destination).is_ok() {
                        Err(install_failed(format!(
                            "Failed to install ngrok and restored the existing binary: {error}"
                        )))
                    } else {
                        Err(install_failed(format!(
                            "Failed to install ngrok and restore the existing binary; manual recovery required: {error}"
                        )))
                    }
                }
            }
        }
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => {
            std::fs::rename(&staging, destination)
                .map_err(|error| install_failed(format!("Failed to install ngrok: {error}")))
        }
        Err(error) => Err(install_failed(format!(
            "Failed to inspect existing ngrok binary: {error}"
        ))),
    }
}

/// Removes a temporary file when dropped. A file that is already gone is not an error.
struct TempFileGuard {
    path: PathBuf,
}

impl TempFileGuard {
    fn new(path: PathBuf) -> Self {
        Self { path }
    }
}

impl Drop for TempFileGuard {
    fn drop(&mut self) {
        let _ = std::fs::remove_file(&self.path);
    }
}

/// Removes a temporary folder and its contents when dropped.
struct TempDirGuard {
    path: PathBuf,
}

impl TempDirGuard {
    fn new(path: PathBuf) -> Self {
        Self { path }
    }
}

impl Drop for TempDirGuard {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.path);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_http::{LoopbackServer, Route};
    use sha2::{Digest, Sha256};
    use std::io::{Cursor, Write};

    const PAYLOAD: &[u8] = b"#!/bin/sh\necho test-only ngrok\n";

    fn zip_bytes(entries: &[(&str, &[u8])]) -> Vec<u8> {
        let mut writer = zip::ZipWriter::new(Cursor::new(Vec::new()));
        for (name, body) in entries {
            writer
                .start_file(*name, zip::write::SimpleFileOptions::default())
                .unwrap();
            writer.write_all(body).unwrap();
        }
        writer.finish().unwrap().into_inner()
    }

    fn sha256_hex(bytes: &[u8]) -> String {
        format!("{:x}", Sha256::digest(bytes))
    }

    fn release_archive() -> Vec<u8> {
        zip_bytes(&[(binary_file_name(), PAYLOAD)])
    }

    fn archive_route(platform: &str, body: Vec<u8>) -> Route {
        Route::bytes(&format!("/ngrok-v3-stable-{platform}.zip"), body)
    }

    /// An index that points at the loopback archive. `{base}` is filled in by the fixture.
    fn index_route(platform: &str, checksum: &str) -> Route {
        let body = format!(
            r#"<a href="{{base}}/ngrok-v3-stable-{platform}.zip">download</a><input readonly value="{checksum}">"#
        );
        Route {
            path: "/index".to_string(),
            content_type: "application/json",
            body: body.into_bytes(),
        }
    }

    fn loopback_source(server: &LoopbackServer) -> InstallSource {
        InstallSource {
            index_url: server.url("/index").to_string(),
            enforce_archive_policy: false,
            limits: PRODUCTION_LIMITS,
        }
    }

    fn managed_root() -> (tempfile::TempDir, PathBuf) {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path().canonicalize().unwrap();
        (dir, root)
    }

    fn leftovers(root: &Path) -> Vec<String> {
        std::fs::read_dir(root)
            .unwrap()
            .map(|entry| entry.unwrap().file_name().to_string_lossy().into_owned())
            .filter(|name| name.as_str() != binary_file_name())
            .collect()
    }

    #[test]
    fn index_parsing_returns_the_platform_archive_and_its_sha256() {
        let checksum = "A".repeat(64);
        let body = format!(
            r#"<a href="https://bin.equinox.io/a/ngrok-v3-3.0.0-darwin-arm64.zip">x</a><input value="{checksum}">"#
        );
        let (url, sha) = parse_archive_index(&body, "darwin-arm64").unwrap();
        assert_eq!(
            url,
            "https://bin.equinox.io/a/ngrok-v3-3.0.0-darwin-arm64.zip"
        );
        assert_eq!(sha, "a".repeat(64), "the digest is normalized to lowercase");
    }

    #[test]
    fn index_parsing_rejects_missing_malformed_and_other_platform_checksums() {
        let link = r#"<a href="https://bin.equinox.io/a/ngrok-v3-3.0.0-darwin-arm64.zip">x</a>"#;
        let missing = parse_archive_index(link, "darwin-arm64").unwrap_err();
        assert_eq!(missing.code, CoreErrorCode::DownloadUnavailable);

        let short = format!(r#"{link}<input value="{}">"#, "a".repeat(63));
        let malformed = parse_archive_index(&short, "darwin-arm64").unwrap_err();
        assert_eq!(malformed.code, CoreErrorCode::DownloadUnavailable);

        let other = parse_archive_index(
            &format!(r#"{link}<input value="{}">"#, "a".repeat(64)),
            "linux-amd64",
        )
        .unwrap_err();
        assert_eq!(other.code, CoreErrorCode::DownloadUnavailable);
    }

    #[test]
    fn archive_policy_accepts_only_https_bin_equinox_hosts() {
        assert!(validate_archive_url("https://bin.equinox.io/a/ngrok.zip").is_ok());
        assert!(validate_archive_url("HTTPS://BIN.EQUINOX.IO/a/ngrok.zip").is_ok());

        for rejected in [
            "http://bin.equinox.io/a/ngrok.zip",
            "https://dl.equinox.io/a/ngrok.zip",
            "https://evil.example/ngrok.zip",
            "https://127.0.0.1/ngrok.zip",
            "https://bin.equinox.io:8443/ngrok.zip",
            "https://user:pass@bin.equinox.io/ngrok.zip",
            "https://bin.equinox.io/ngrok.zip#fragment",
            "not a url",
        ] {
            let error = validate_archive_url(rejected).unwrap_err();
            assert_eq!(
                error.code,
                CoreErrorCode::NgrokDownloadRejected,
                "{rejected}"
            );
        }
    }

    #[test]
    fn entry_names_must_be_strict_relative_paths() {
        assert!(safe_entry_name("ngrok").is_ok());
        assert!(safe_entry_name("bin/ngrok").is_ok());
        for unsafe_name in ["../ngrok", "/ngrok", "a\\b", "C:ngrok", "", "a\0b"] {
            assert_eq!(
                safe_entry_name(unsafe_name).unwrap_err().code,
                CoreErrorCode::NgrokArchiveInvalid,
                "{unsafe_name:?}"
            );
        }
    }

    #[tokio::test]
    async fn installs_the_verified_archive_from_the_index() {
        let platform = platform().expect("test host has a platform");
        let archive = release_archive();
        let checksum = sha256_hex(&archive);
        let server = LoopbackServer::start(
            vec![
                index_route(platform, &checksum),
                archive_route(platform, archive),
            ],
            2,
        );
        let data_dir_temp = tempfile::tempdir().unwrap();
        let data_dir = data_dir_temp.path().canonicalize().unwrap();
        let root = data_dir.join("ngrok");
        let progress = std::sync::Arc::new(std::sync::Mutex::new(Vec::new()));
        let seen = progress.clone();

        let installed = install_binary(&data_dir, &loopback_source(&server), move |value| {
            seen.lock().unwrap().push(value)
        })
        .await
        .unwrap();

        assert_eq!(installed, root.join(binary_file_name()));
        assert_eq!(std::fs::read(&installed).unwrap(), PAYLOAD);
        assert!(
            leftovers(&root).is_empty(),
            "no archive or staging files remain"
        );
        assert_eq!(progress.lock().unwrap().last(), Some(&100));
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let mode = std::fs::metadata(&installed).unwrap().permissions().mode();
            assert_eq!(mode & 0o777, 0o755);
        }
        server.finish();
    }

    #[tokio::test]
    async fn a_checksum_mismatch_leaves_no_binary_and_no_temporary_files() {
        let archive = release_archive();
        let server = LoopbackServer::start(vec![Route::bytes("/archive.zip", archive)], 2);
        let (_dir, root) = managed_root();
        let url = server.url("/archive.zip");
        let wrong = sha256_hex(b"something else entirely");
        let source = InstallSource {
            index_url: String::new(),
            enforce_archive_policy: false,
            limits: PRODUCTION_LIMITS,
        };

        let error = install_archive(&url, &wrong, &root, &source, |_| {})
            .await
            .unwrap_err();

        assert_eq!(error.code, CoreErrorCode::DownloadChecksumMismatch);
        assert!(!root.join(binary_file_name()).exists());
        assert!(leftovers(&root).is_empty(), "{:?}", leftovers(&root));
        server.finish();
    }

    #[tokio::test]
    async fn an_archive_over_the_download_limit_is_rejected_before_extraction() {
        let archive = release_archive();
        let checksum = sha256_hex(&archive);
        let server = LoopbackServer::start(vec![Route::bytes("/archive.zip", archive)], 2);
        let (_dir, root) = managed_root();
        let source = InstallSource {
            index_url: String::new(),
            enforce_archive_policy: false,
            limits: Limits {
                max_archive_bytes: 16,
                ..PRODUCTION_LIMITS
            },
        };

        let error = install_archive(
            &server.url("/archive.zip"),
            &checksum,
            &root,
            &source,
            |_| {},
        )
        .await
        .unwrap_err();

        assert_eq!(error.code, CoreErrorCode::DownloadTooLarge);
        assert!(!root.join(binary_file_name()).exists());
        server.finish();
    }

    #[test]
    fn extraction_enforces_entry_count_names_and_expanded_size() {
        let (dir, root) = managed_root();
        let archive_path = dir.path().join("archive.zip");
        let staging = root.join("staging");
        std::fs::create_dir(&staging).unwrap();
        let limits = PRODUCTION_LIMITS;

        let too_many = zip_bytes(&[("a", b"1"), ("b", b"2"), ("c", b"3")]);
        std::fs::write(&archive_path, &too_many).unwrap();
        let small_count = Limits {
            max_entries: 2,
            ..limits
        };
        assert_eq!(
            extract_archive(&archive_path, &staging, &small_count)
                .unwrap_err()
                .code,
            CoreErrorCode::NgrokArchiveInvalid
        );

        let traversal = zip_bytes(&[("../escape", b"x")]);
        std::fs::write(&archive_path, &traversal).unwrap();
        assert_eq!(
            extract_archive(&archive_path, &staging, &limits)
                .unwrap_err()
                .code,
            CoreErrorCode::NgrokArchiveInvalid
        );
        assert!(!root.join("escape").exists());

        let big = zip_bytes(&[("ngrok", &[7_u8; 64])]);
        std::fs::write(&archive_path, &big).unwrap();
        let small_total = Limits {
            max_extracted_bytes: 8,
            ..limits
        };
        assert_eq!(
            extract_archive(&archive_path, &staging, &small_total)
                .unwrap_err()
                .code,
            CoreErrorCode::NgrokArchiveInvalid
        );
    }

    #[test]
    fn swapping_in_replaces_an_existing_binary_only_when_the_new_one_is_in_place() {
        let (_dir, root) = managed_root();
        let staging_dir = root.join("staging");
        std::fs::create_dir(&staging_dir).unwrap();
        let staged = staging_dir.join(binary_file_name());
        std::fs::write(&staged, b"new").unwrap();
        let destination = root.join(binary_file_name());
        std::fs::write(&destination, b"old").unwrap();

        swap_in_binary(&staged, &destination, &root).unwrap();

        assert_eq!(std::fs::read(&destination).unwrap(), b"new");
        assert!(leftovers(&root).iter().all(|name| name == "staging"));
    }

    #[cfg(unix)]
    #[test]
    fn a_failed_swap_restores_the_previous_binary() {
        use std::os::unix::fs::PermissionsExt;
        let (_dir, root) = managed_root();
        let staging_dir = root.join("staging");
        std::fs::create_dir(&staging_dir).unwrap();
        let staged = staging_dir.join("ngrok");
        std::fs::write(&staged, b"new").unwrap();
        let destination = root.join("ngrok");
        std::fs::write(&destination, b"old").unwrap();
        // Moving the staged file out of a read-only folder fails after the
        // existing binary was moved aside, which exercises the rollback.
        std::fs::set_permissions(&staging_dir, std::fs::Permissions::from_mode(0o555)).unwrap();

        let error = swap_in_binary(&staged, &destination, &root).unwrap_err();

        std::fs::set_permissions(&staging_dir, std::fs::Permissions::from_mode(0o755)).unwrap();
        assert_eq!(error.code, CoreErrorCode::NgrokInstallFailed);
        assert!(
            error.message.contains("restored the existing binary"),
            "{}",
            error.message
        );
        assert_eq!(std::fs::read(&destination).unwrap(), b"old");
        assert!(leftovers(&root)
            .iter()
            .all(|name| !name.contains("rollback")));
    }

    #[cfg(unix)]
    #[test]
    fn a_symbolic_link_in_place_of_the_binary_is_never_replaced() {
        let (_dir, root) = managed_root();
        let staging_dir = root.join("staging");
        std::fs::create_dir(&staging_dir).unwrap();
        let staged = staging_dir.join("ngrok");
        std::fs::write(&staged, b"new").unwrap();
        let target = root.join("elsewhere");
        std::fs::write(&target, b"untouched").unwrap();
        let destination = root.join("ngrok");
        std::os::unix::fs::symlink(&target, &destination).unwrap();

        let error = swap_in_binary(&staged, &destination, &root).unwrap_err();

        assert_eq!(error.code, CoreErrorCode::NgrokInstallFailed);
        assert_eq!(std::fs::read(&target).unwrap(), b"untouched");
    }
}
