use std::path::Path;

use crate::error::{CoreError, CoreErrorCode};

use super::BackupRecord;

/// Deletes one validated backup archive and rebuilds its shared catalog.
pub fn delete_backup(
    backup_dir: &Path,
    server_id: &str,
    backup_name: &str,
) -> Result<Vec<BackupRecord>, CoreError> {
    super::engine::delete_backup(backup_dir, server_id, backup_name).map_err(|message| {
        let code = if message.to_ascii_lowercase().contains("name") {
            CoreErrorCode::BackupInvalidName
        } else if message.contains("not found") {
            CoreErrorCode::BackupNotFound
        } else if message.to_ascii_lowercase().contains("manifest")
            || message.to_ascii_lowercase().contains("archive")
        {
            CoreErrorCode::BackupCorruptArchive
        } else {
            CoreErrorCode::BackupIo
        };
        let safe_message = match code {
            CoreErrorCode::BackupInvalidName => "Backup name is invalid.",
            CoreErrorCode::BackupNotFound => "Backup was not found.",
            CoreErrorCode::BackupCorruptArchive => {
                "Backup archive is corrupt or fails integrity validation."
            }
            _ => "Backup could not be deleted.",
        };
        CoreError::new(code, safe_message)
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::backups::{BackupOrigin, CreateBackupRequest};
    use crate::error::CoreErrorCode;
    use std::path::{Path, PathBuf};

    fn create_backup_fixture(root: &Path, backup_name: &str) -> (PathBuf, PathBuf) {
        let source = root.join("server");
        let backup_dir = root.join("backups");
        std::fs::create_dir_all(source.join("world")).expect("fixture source directory");
        std::fs::write(source.join("server.properties"), b"motd=test\n")
            .expect("fixture server properties");
        std::fs::write(source.join("world/level.dat"), b"level data").expect("fixture world data");

        let result = super::super::create_backup(
            &source,
            &backup_dir,
            CreateBackupRequest {
                server_id: "server-1".to_string(),
                backup_name: Some(backup_name.to_string()),
                sources: None,
                compression_level: Some(5),
                origin: BackupOrigin::Manual,
            },
            None,
            &mut |_| {},
        )
        .expect("create valid backup fixture");

        (backup_dir, root.join("backups").join(result.backup_name))
    }

    #[test]
    fn deletes_a_valid_backup_and_rebuilds_the_catalog() {
        let root = tempfile::tempdir().expect("temporary backup directory");
        let (backup_dir, archive) = create_backup_fixture(root.path(), "manual.zip");

        let records =
            delete_backup(&backup_dir, "server-1", "manual.zip").expect("delete valid backup");

        assert!(!archive.exists());
        assert!(records.is_empty());
        assert!(backup_dir.join(".mc-vector-backup-catalog.json").is_file());
    }

    #[test]
    fn rejects_invalid_and_overlong_archive_names_without_touching_archives() {
        let root = tempfile::tempdir().expect("temporary backup directory");
        let backup_dir = root.path().join("backups");
        std::fs::create_dir_all(&backup_dir).expect("backup directory");
        let sentinel = backup_dir.join("keep.zip");
        std::fs::write(&sentinel, b"keep").expect("sentinel archive");

        let invalid = delete_backup(&backup_dir, "server-1", "bad?.zip").unwrap_err();
        assert_eq!(invalid.code, CoreErrorCode::BackupInvalidName);

        let at_limit = format!("{}.zip", "a".repeat(251));
        let missing = delete_backup(&backup_dir, "server-1", &at_limit)
            .expect_err("valid max-length name should reach lookup");
        assert_eq!(missing.code, CoreErrorCode::BackupNotFound);

        let over_limit = format!("{}.zip", "a".repeat(252));
        let invalid = delete_backup(&backup_dir, "server-1", &over_limit)
            .expect_err("overlong name must be rejected");
        assert_eq!(invalid.code, CoreErrorCode::BackupInvalidName);
        assert!(sentinel.exists());
    }

    #[test]
    fn reports_missing_and_wrong_server_archives_without_deleting_them() {
        let root = tempfile::tempdir().expect("temporary backup directory");
        let (backup_dir, archive) = create_backup_fixture(root.path(), "manual.zip");

        let missing = delete_backup(&backup_dir, "server-1", "missing.zip")
            .expect_err("missing backup must be reported");
        assert_eq!(missing.code, CoreErrorCode::BackupNotFound);

        let wrong_server = delete_backup(&backup_dir, "server-2", "manual.zip")
            .expect_err("a backup owned by another server must be rejected");
        assert_eq!(wrong_server.code, CoreErrorCode::BackupCorruptArchive);
        assert!(archive.is_file());
    }

    #[cfg(unix)]
    #[test]
    fn refuses_to_delete_a_symlinked_archive_target() {
        use std::os::unix::fs::symlink;

        let root = tempfile::tempdir().expect("temporary backup directory");
        let (backup_dir, archive) = create_backup_fixture(root.path(), "manual.zip");
        let linked_archive = backup_dir.join("linked.zip");
        symlink(&archive, &linked_archive).expect("archive symlink");

        let error = delete_backup(&backup_dir, "server-1", "linked.zip")
            .expect_err("symlinked archive must not be deleted");

        assert_eq!(error.code, CoreErrorCode::BackupCorruptArchive);
        assert!(archive.is_file());
        assert!(linked_archive
            .symlink_metadata()
            .unwrap()
            .file_type()
            .is_symlink());
    }
    #[test]
    fn unavailable_backup_root_returns_io_error() {
        let root = tempfile::tempdir().unwrap();
        let error = delete_backup(&root.path().join("absent"), "s", "valid.zip").unwrap_err();
        assert_eq!(error.code, CoreErrorCode::BackupIo);
    }
    #[test]
    fn traversal_name_returns_invalid_name_code() {
        let root = tempfile::tempdir().unwrap();
        let sentinel = root.path().join("keep.zip");
        std::fs::write(&sentinel, b"keep").unwrap();
        let error = delete_backup(root.path(), "s", "../keep.zip").unwrap_err();
        assert_eq!(std::fs::read(sentinel).unwrap(), b"keep");
        assert_eq!(error.code, CoreErrorCode::BackupInvalidName);
    }
}
