use std::path::Path;

use super::BackupProgress;
use crate::error::{CoreError, CoreErrorCode};

/// Transactionally replaces a managed server tree with a verified archive.
pub fn restore_backup(archive: &Path, target_dir: &Path, server_id: &str) -> Result<(), CoreError> {
    restore_backup_with_progress(archive, target_dir, server_id, &mut |_| {})
}

/// Transactionally restores a backup and reports each completed archive file.
///
/// File events advance from 0.0 through 0.99 while extracting to a staging
/// directory. The final 1.0 event, with an empty `current_file`, is emitted
/// only after the staged tree is verified and atomically installed. A failed
/// restore returns an error without a successful terminal event.
pub fn restore_backup_with_progress(
    archive: &Path,
    target_dir: &Path,
    server_id: &str,
    progress: &mut dyn FnMut(BackupProgress),
) -> Result<(), CoreError> {
    super::engine::transactional_restore_archive_with_progress(
        archive, target_dir, server_id, progress,
    )
    .map_err(|message| {
        let lower = message.to_ascii_lowercase();
        if lower.contains("archive")
            || lower.contains("manifest")
            || lower.contains("checksum")
            || lower.contains("entry")
            || lower.contains("zip")
        {
            CoreError::new(
                CoreErrorCode::BackupCorruptArchive,
                "Backup archive is corrupt or fails integrity validation.",
            )
        } else {
            CoreError::new(
                CoreErrorCode::BackupRestoreFailed,
                "Backup could not be restored safely.",
            )
        }
    })
}

pub fn extract_managed_item(archive: &Path, destination: &Path) -> Result<(), CoreError> {
    super::engine::extract_item(archive, destination).map_err(|_| {
        CoreError::new(
            CoreErrorCode::BackupCorruptArchive,
            "Archive could not be extracted safely.",
        )
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::backups::{BackupOrigin, CreateBackupRequest};
    use crate::error::CoreErrorCode;
    use std::io::Write;
    use std::path::{Path, PathBuf};

    fn create_backup_fixture(root: &Path, backup_name: &str) -> PathBuf {
        let source = root.join("source");
        let backup_dir = root.join("backups");
        std::fs::create_dir_all(source.join("world/region")).expect("fixture source directories");
        std::fs::write(source.join("server.properties"), b"motd=restored\n")
            .expect("fixture properties");
        std::fs::write(source.join("world/region/r.0.0.mca"), b"region bytes")
            .expect("fixture region");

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

        backup_dir.join(result.backup_name)
    }

    fn write_zip(path: &Path, entries: &[(&str, &[u8])]) {
        let file = std::fs::File::create(path).expect("create ZIP fixture");
        let mut zip = zip::ZipWriter::new(file);
        let options = zip::write::SimpleFileOptions::default()
            .compression_method(zip::CompressionMethod::Stored);
        for (name, contents) in entries {
            zip.start_file(*name, options)
                .expect("write ZIP entry header");
            zip.write_all(contents).expect("write ZIP entry contents");
        }
        zip.finish().expect("finish ZIP fixture");
    }

    #[test]
    fn restores_verified_archive_transactionally_and_emits_terminal_progress_last() {
        let root = tempfile::tempdir().expect("temporary restore directory");
        let archive = create_backup_fixture(root.path(), "manual.zip");
        let target = root.path().join("server");
        std::fs::create_dir_all(&target).expect("existing server directory");
        std::fs::write(target.join("stale.txt"), b"remove me").expect("stale server file");
        let mut updates = Vec::new();

        restore_backup_with_progress(&archive, &target, "server-1", &mut |update| {
            updates.push(update)
        })
        .expect("restore valid backup");

        assert_eq!(
            std::fs::read(target.join("server.properties")).unwrap(),
            b"motd=restored\n"
        );
        assert_eq!(
            std::fs::read(target.join("world/region/r.0.0.mca")).unwrap(),
            b"region bytes"
        );
        assert!(!target.join("stale.txt").exists());
        assert_eq!(updates.last().map(|update| update.fraction), Some(1.0));
        assert_eq!(updates.last().unwrap().current_file, "");
        assert_eq!(
            updates
                .iter()
                .filter(|update| update.fraction == 1.0)
                .count(),
            1
        );
        for update in &updates[..updates.len() - 1] {
            assert!(update.fraction > 0.0 && update.fraction < 1.0);
            assert!(!Path::new(&update.current_file).is_absolute());
        }
    }

    #[test]
    fn failed_validation_keeps_the_existing_target_and_emits_no_success_terminal_event() {
        let root = tempfile::tempdir().expect("temporary restore directory");
        let archive = root.path().join("broken.zip");
        std::fs::write(&archive, b"not a zip archive").expect("corrupt archive fixture");
        let target = root.path().join("server");
        std::fs::create_dir_all(&target).expect("existing server directory");
        std::fs::write(target.join("keep.txt"), b"preserve").expect("existing server data");
        let mut updates = Vec::new();

        let error = restore_backup_with_progress(&archive, &target, "server-1", &mut |update| {
            updates.push(update)
        })
        .expect_err("corrupt archive must fail validation");

        assert_eq!(error.code, CoreErrorCode::BackupCorruptArchive);
        assert_eq!(std::fs::read(target.join("keep.txt")).unwrap(), b"preserve");
        assert!(!updates.iter().any(|update| update.fraction == 1.0));
    }

    #[test]
    fn rejects_archive_path_traversal_before_writing_outside_the_restore_target() {
        let root = tempfile::tempdir().expect("temporary restore directory");
        let archive = root.path().join("traversal.zip");
        write_zip(&archive, &[("../outside.txt", b"must not escape")]);
        let target = root.path().join("server");
        std::fs::create_dir_all(&target).expect("existing server directory");
        std::fs::write(target.join("keep.txt"), b"preserve").expect("existing server data");
        let outside = root.path().join("outside.txt");

        let error = restore_backup(&archive, &target, "server-1")
            .expect_err("traversal archive must be rejected");

        assert_eq!(error.code, CoreErrorCode::BackupCorruptArchive);
        assert_eq!(std::fs::read(target.join("keep.txt")).unwrap(), b"preserve");
        assert!(!outside.exists());
    }

    #[cfg(unix)]
    #[test]
    fn refuses_to_replace_a_symlinked_restore_target() {
        use std::os::unix::fs::symlink;

        let root = tempfile::tempdir().expect("temporary restore directory");
        let archive = create_backup_fixture(root.path(), "manual.zip");
        let outside = tempfile::tempdir().expect("temporary external target");
        std::fs::write(outside.path().join("keep.txt"), b"external data").expect("external data");
        let target = root.path().join("server");
        symlink(outside.path(), &target).expect("restore target symlink");

        let error = restore_backup(&archive, &target, "server-1")
            .expect_err("restore target symlink must be rejected");

        assert_eq!(error.code, CoreErrorCode::BackupRestoreFailed);
        assert_eq!(
            std::fs::read(outside.path().join("keep.txt")).unwrap(),
            b"external data"
        );
        assert!(target.symlink_metadata().unwrap().file_type().is_symlink());
    }
}
