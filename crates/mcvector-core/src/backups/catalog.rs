use std::path::Path;
use std::sync::atomic::AtomicBool;

use crate::error::{CoreError, CoreErrorCode};
use crate::managed_path::is_link_or_reparse_point;

use super::BackupRecord;

#[derive(Clone, Debug, Default, serde::Serialize, serde::Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct BackupRetentionReport {
    pub deleted_names: Vec<String>,
    pub failed_delete_count: u32,
    pub records: Vec<BackupRecord>,
}

/// Reads archive manifests and rebuilds the shared catalog for a managed
/// backup directory. A missing directory is an empty catalog.
pub fn list_backups(backup_dir: &Path, server_id: &str) -> Result<Vec<BackupRecord>, CoreError> {
    // A server can exist before its first backup has created this directory.
    // Do not rebuild the on-disk catalog in that case; there is nothing to list.
    reject_symlinked_dir(backup_dir)?;
    match std::fs::metadata(backup_dir) {
        Ok(metadata) if metadata.is_dir() => {}
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok(Vec::new()),
        Ok(_) => {
            return Err(catalog_error(
                "Backup directory is not a directory".to_string(),
            ))
        }
        Err(error) => {
            return Err(catalog_error(format!(
                "Failed to inspect backup directory: {error}"
            )))
        }
    }
    super::engine::rebuild_backup_catalog(backup_dir, server_id).map_err(catalog_error)
}

pub fn rebuild_backup_catalog(
    backup_dir: &Path,
    server_id: &str,
    cancellation: Option<&AtomicBool>,
) -> Result<Vec<BackupRecord>, CoreError> {
    reject_symlinked_dir(backup_dir)?;
    super::engine::rebuild_backup_catalog_with_cancellation(backup_dir, server_id, cancellation)
        .map_err(|message| catalog_error(message))
}

pub fn apply_retention(
    backup_dir: &Path,
    server_id: &str,
    retain_count: u32,
    retain_days: u32,
    cancellation: Option<&AtomicBool>,
) -> Result<BackupRetentionReport, CoreError> {
    apply_retention_at(
        backup_dir,
        server_id,
        retain_count,
        retain_days,
        now_millis(),
        cancellation,
    )
}

pub fn apply_retention_at(
    backup_dir: &Path,
    server_id: &str,
    retain_count: u32,
    retain_days: u32,
    now_millis: u128,
    cancellation: Option<&AtomicBool>,
) -> Result<BackupRetentionReport, CoreError> {
    reject_symlinked_dir(backup_dir)?;
    super::engine::apply_retention(
        backup_dir,
        server_id,
        retain_count,
        retain_days,
        now_millis,
        cancellation,
    )
    .map_err(catalog_error)
}

/// The catalog is written inside `backup_dir`; following a link there could
/// write it outside the managed backup root. A missing directory is left to
/// the caller's own handling.
fn reject_symlinked_dir(backup_dir: &Path) -> Result<(), CoreError> {
    match std::fs::symlink_metadata(backup_dir) {
        Ok(metadata) if is_link_or_reparse_point(&metadata) => Err(catalog_error(
            "Backup directory must not be a symbolic link".to_string(),
        )),
        _ => Ok(()),
    }
}

fn now_millis() -> u128 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|duration| duration.as_millis())
        .unwrap_or(0)
}

fn catalog_error(message: String) -> CoreError {
    if message == super::AUTOMATIC_BACKUP_CANCELLED_ERROR {
        CoreError::cancelled()
    } else {
        CoreError::new(
            CoreErrorCode::BackupCatalogFailed,
            "Backup catalog could not be read or written.",
        )
    }
}

#[cfg(test)]
mod tests {
    use std::sync::atomic::AtomicBool;

    use crate::error::CoreErrorCode;

    #[test]
    fn listing_server_without_backup_directory_is_empty() {
        let root = tempfile::tempdir().expect("temporary directory");
        let missing = root.path().join("server-1").join("backups");

        let records = super::list_backups(&missing, "server-1").expect("empty catalog");

        assert!(records.is_empty());
        assert!(!missing.exists());
    }

    #[test]
    fn rejects_non_directory_and_maps_pre_cancelled_catalog_work() {
        let root = tempfile::tempdir().expect("temporary directory");
        let file = root.path().join("backups");
        std::fs::write(&file, b"not a directory").expect("fixture file");

        let error = super::list_backups(&file, "server-1").unwrap_err();
        assert_eq!(error.code, CoreErrorCode::BackupCatalogFailed);

        let missing = root.path().join("missing");
        let cancellation = AtomicBool::new(true);
        let error =
            super::rebuild_backup_catalog(&missing, "server-1", Some(&cancellation)).unwrap_err();
        assert_eq!(error.code, CoreErrorCode::OperationCancelled);

        let error = super::apply_retention_at(&missing, "server-1", 1, 1, 0, Some(&cancellation))
            .unwrap_err();
        assert_eq!(error.code, CoreErrorCode::OperationCancelled);
        assert!(!missing.exists());
    }

    #[cfg(unix)]
    #[test]
    fn catalog_rebuild_ignores_symlinked_archives() {
        use std::os::unix::fs::symlink;

        let root = tempfile::tempdir().expect("temporary directory");
        let source = root.path().join("source");
        let outside = root.path().join("outside");
        let managed = root.path().join("managed");
        std::fs::create_dir_all(&source).unwrap();
        std::fs::create_dir_all(&outside).unwrap();
        std::fs::create_dir_all(&managed).unwrap();
        std::fs::write(source.join("server.properties"), b"online-mode=true").unwrap();

        let archive = super::super::create::create_backup(
            &source,
            &outside,
            super::super::CreateBackupRequest {
                server_id: "server-1".to_string(),
                backup_name: Some("outside.zip".to_string()),
                sources: None,
                compression_level: None,
                origin: super::super::BackupOrigin::Manual,
            },
            None,
            &mut |_| {},
        )
        .expect("outside archive fixture");
        symlink(
            outside.join(archive.backup_name),
            managed.join("linked.zip"),
        )
        .unwrap();

        let records = super::rebuild_backup_catalog(&managed, "server-1", None)
            .expect("catalog should skip linked entries");

        assert!(records.is_empty());
        assert!(managed
            .join("linked.zip")
            .symlink_metadata()
            .unwrap()
            .file_type()
            .is_symlink());
        assert!(outside.join("outside.zip").is_file());
    }

    #[cfg(unix)]
    #[test]
    fn listing_rejects_a_symlinked_backup_directory() {
        use std::os::unix::fs::symlink;

        let root = tempfile::tempdir().expect("temporary directory");
        let outside = root.path().join("outside");
        let linked = root.path().join("linked");
        std::fs::create_dir(&outside).unwrap();
        symlink(&outside, &linked).unwrap();

        let error = super::list_backups(&linked, "server-1").unwrap_err();

        assert_eq!(error.code, CoreErrorCode::BackupCatalogFailed);
        assert!(!outside.join(".mc-vector-backup-catalog.json").exists());
    }
}
