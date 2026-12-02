//! Shared, framework-independent backup operations.
//!
//! Paths passed here must already have been resolved below a managed root.
//! Callers are responsible for server registration and per-server operation
//! locking; this module revalidates archive names and filesystem entries.

pub mod auto;
pub mod catalog;
pub mod create;
pub mod delete;
mod engine;
pub mod estimate;
pub mod restore;
pub mod tags;

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

pub use catalog::{apply_retention, list_backups, BackupRetentionReport};
pub use create::{create_backup, CreateBackupRequest, CreateBackupResult};
pub use delete::delete_backup;
pub use estimate::{
    estimate_backup, estimate_backup_duration_ms, BackupDurationSample, BackupEstimate,
};
pub use restore::{restore_backup, restore_backup_with_progress};
pub use tags::{backup_metadata_entry, load_backup_metadata, set_backup_tags};

pub const AUTOMATIC_BACKUP_CANCELLED_ERROR: &str = "automatic-backup-cancelled";

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ManagedBackupPaths {
    pub server_dir: PathBuf,
    pub backup_dir: PathBuf,
}

/// Resolves the server and backup folders through the shared managed-path
/// policy. Callers must still acquire the server operation lock before using
/// these paths for a mutation.
pub fn resolve_managed_paths(
    app_data_dir: &Path,
    server_id: &str,
    create_backup_dir: bool,
) -> Result<ManagedBackupPaths, crate::error::CoreError> {
    use crate::error::{CoreError, CoreErrorCode};
    use crate::managed_path::{
        resolve_managed_request, validate_server_id, ManagedPathRequest, ManagedRoot,
    };

    let server_id = validate_server_id(server_id)
        .map_err(|_| CoreError::new(CoreErrorCode::ServerInvalidName, "Server ID is invalid."))?;
    let server_dir = resolve_managed_request(
        app_data_dir,
        &ManagedPathRequest {
            root: ManagedRoot::Servers,
            server_id: Some(server_id.clone()),
            relative_path: String::new(),
        },
        false,
    )
    .map_err(|_| {
        CoreError::new(
            CoreErrorCode::ServerUnmanaged,
            "Server folder is not managed.",
        )
    })?;
    let backup_dir = resolve_managed_request(
        app_data_dir,
        &ManagedPathRequest {
            root: ManagedRoot::Backups,
            server_id: Some(server_id),
            relative_path: String::new(),
        },
        create_backup_dir,
    )
    .map_err(|_| CoreError::new(CoreErrorCode::BackupIo, "Backup folder is unavailable."))?;
    Ok(ManagedBackupPaths {
        server_dir,
        backup_dir,
    })
}

/// Acquires the shared core operation guard used by native backup mutations.
pub async fn acquire_operation(
    operations: &crate::operations::ServerOperationManager,
    server_id: &str,
    kind: crate::operations::OperationKind,
) -> Result<crate::operations::OperationGuard, crate::error::CoreError> {
    let server_id = crate::managed_path::validate_server_id(server_id).map_err(|_| {
        crate::error::CoreError::new(
            crate::error::CoreErrorCode::ServerInvalidName,
            "Server ID is invalid.",
        )
    })?;
    operations.acquire(&server_id, kind).await.map_err(|_| {
        crate::error::CoreError::new(
            crate::error::CoreErrorCode::ServerOperationFailed,
            "Another server operation is in progress.",
        )
    })
}

/// Metadata recorded in every full backup archive and exposed by the catalog.
#[derive(Clone, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct BackupRecord {
    pub backup_id: String,
    pub server_id: String,
    pub archive_path: String,
    pub kind: String,
    pub consistency: String,
    pub origin: String,
    pub created_at: String,
    pub file_count: u64,
    pub total_bytes: u64,
    pub archive_sha256: String,
    pub manifest_version: u32,
    pub restore_eligible: bool,
    #[serde(default)]
    pub duration_ms: Option<u64>,
}

/// Origin marker persisted in the archive manifest.
#[derive(Clone, Copy, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum BackupOrigin {
    Manual,
    Automatic,
}

impl BackupOrigin {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Manual => "manual",
            Self::Automatic => "automatic",
        }
    }
}

/// Progress from archive creation. `fraction` is normalized to 0.0–1.0;
/// `current_file` is relative to the managed server root.
#[derive(Clone, Debug, PartialEq)]
pub struct BackupProgress {
    pub fraction: f32,
    pub current_file: String,
}

/// The tag-and-note catalog used by the existing Backups view.
#[derive(Clone, Debug, Default, Deserialize, Serialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct BackupMetadataCatalog {
    pub last_backup_name: Option<String>,
    #[serde(default)]
    pub latest_snapshot: BTreeMap<String, BackupSnapshotEntry>,
    #[serde(default)]
    pub entries: BTreeMap<String, BackupMetadataEntry>,
}

#[derive(Clone, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct BackupSnapshotEntry {
    pub size: u64,
    pub modified: u64,
}

#[derive(Clone, Debug, Default, Deserialize, Serialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct BackupMetadataEntry {
    #[serde(default)]
    pub tags: Vec<String>,
    #[serde(default)]
    pub note: String,
    #[serde(default)]
    pub created_at: String,
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::error::CoreErrorCode;
    use crate::operations::OperationKind;

    #[test]
    fn resolves_managed_paths_for_a_max_length_server_id() {
        let root = tempfile::tempdir().expect("temporary app data directory");
        let server_id = "s".repeat(128);
        let server_dir = root.path().join("servers").join(&server_id);
        std::fs::create_dir_all(&server_dir).expect("managed server directory");
        std::fs::create_dir_all(root.path().join("backups")).expect("managed backups root");

        let paths = resolve_managed_paths(root.path(), &format!(" {server_id} "), false)
            .expect("resolve trimmed max-length server id");

        assert_eq!(
            paths.server_dir,
            std::fs::canonicalize(&server_dir).unwrap()
        );
        assert_eq!(
            paths.backup_dir,
            std::fs::canonicalize(root.path().join("backups"))
                .unwrap()
                .join(server_id)
        );
    }

    #[test]
    fn creates_the_managed_backups_root_when_requested() {
        let root = tempfile::tempdir().expect("temporary app data directory");
        std::fs::create_dir_all(root.path().join("servers/server-1"))
            .expect("managed server directory");

        let paths = resolve_managed_paths(root.path(), "server-1", true)
            .expect("resolve and create managed backups root");

        assert!(root.path().join("backups").is_dir());
        assert_eq!(
            paths.backup_dir,
            std::fs::canonicalize(root.path().join("backups"))
                .unwrap()
                .join("server-1")
        );
    }

    #[test]
    fn rejects_invalid_server_ids_before_resolving_filesystem_paths() {
        let root = tempfile::tempdir().expect("temporary app data directory");
        let too_long = "s".repeat(129);
        for server_id in ["../outside", "nested/server", "\\\\host", too_long.as_str()] {
            let error = resolve_managed_paths(root.path(), server_id, true)
                .expect_err("unsafe server id must be rejected");

            assert_eq!(
                error.code,
                CoreErrorCode::ServerInvalidName,
                "{server_id:?}"
            );
        }
        assert!(!root.path().join("backups").exists());
    }

    #[test]
    fn maps_a_file_at_the_backups_root_to_backup_io() {
        let root = tempfile::tempdir().expect("temporary app data directory");
        std::fs::create_dir_all(root.path().join("servers/server-1"))
            .expect("managed server directory");
        std::fs::write(root.path().join("backups"), b"not a directory")
            .expect("invalid backups root");

        let error = resolve_managed_paths(root.path(), "server-1", false)
            .expect_err("a file cannot be a managed backups root");

        assert_eq!(error.code, CoreErrorCode::BackupIo);
        assert!(root.path().join("backups").is_file());
    }

    #[cfg(unix)]
    #[test]
    fn maps_a_symlinked_backups_root_to_backup_io_without_touching_its_target() {
        use std::os::unix::fs::symlink;

        let root = tempfile::tempdir().expect("temporary app data directory");
        let outside = tempfile::tempdir().expect("temporary external directory");
        std::fs::create_dir_all(root.path().join("servers/server-1"))
            .expect("managed server directory");
        symlink(outside.path(), root.path().join("backups")).expect("backups root symlink");

        let error = resolve_managed_paths(root.path(), "server-1", false)
            .expect_err("a symlink cannot be a managed backups root");

        assert_eq!(error.code, CoreErrorCode::BackupIo);
        assert!(outside.path().read_dir().unwrap().next().is_none());
    }

    #[cfg(unix)]
    #[test]
    fn refuses_a_server_directory_symlink_outside_the_managed_root() {
        use std::os::unix::fs::symlink;

        let root = tempfile::tempdir().expect("temporary app data directory");
        let outside = tempfile::tempdir().expect("temporary external directory");
        std::fs::create_dir_all(root.path().join("servers")).expect("managed servers root");
        std::fs::create_dir_all(root.path().join("backups")).expect("managed backups root");
        symlink(outside.path(), root.path().join("servers/server-1"))
            .expect("server directory symlink");

        let error = resolve_managed_paths(root.path(), "server-1", true)
            .expect_err("server symlink must be rejected");

        assert_eq!(error.code, CoreErrorCode::ServerUnmanaged);
        assert!(!outside.path().join("server-1").exists());
        assert!(!root.path().join("backups/server-1").exists());
    }

    #[tokio::test]
    async fn acquires_backup_operations_and_rejects_invalid_ids_before_lock_waiting() {
        use std::time::Duration;

        let manager = crate::operations::ServerOperationManager::default();
        let held = acquire_operation(&manager, "server-1", OperationKind::BackupCreate)
            .await
            .expect("valid server operation should acquire");

        let result = tokio::time::timeout(
            Duration::from_secs(1),
            acquire_operation(&manager, "../server-1", OperationKind::BackupRestore),
        )
        .await
        .expect("invalid server ID should fail before waiting on an operation lock");
        let error = match result {
            Ok(_) => panic!("invalid server ID must not acquire an operation lock"),
            Err(error) => error,
        };

        assert_eq!(error.code, CoreErrorCode::ServerInvalidName);
        drop(held);
    }

    #[test]
    fn backup_origin_and_catalog_records_round_trip_through_json() {
        for (origin, serialized) in [
            (BackupOrigin::Manual, "\"manual\""),
            (BackupOrigin::Automatic, "\"automatic\""),
        ] {
            assert_eq!(serde_json::to_string(&origin).unwrap(), serialized);
            assert_eq!(
                serde_json::from_str::<BackupOrigin>(serialized).unwrap(),
                origin
            );
        }

        let record = BackupRecord {
            backup_id: "backup-1".to_string(),
            server_id: "server-1".to_string(),
            archive_path: "manual.zip".to_string(),
            kind: "full".to_string(),
            consistency: "quiesced".to_string(),
            origin: BackupOrigin::Manual.as_str().to_string(),
            created_at: "2026-12-02T00:00:00.000Z".to_string(),
            file_count: 2,
            total_bytes: 19,
            archive_sha256: "a".repeat(64),
            manifest_version: 2,
            restore_eligible: true,
            duration_ms: Some(12),
        };
        let catalog_json = serde_json::to_vec(&vec![record.clone()]).expect("serialize catalog");
        let decoded: Vec<BackupRecord> =
            serde_json::from_slice(&catalog_json).expect("deserialize catalog");

        assert_eq!(decoded, vec![record]);
    }
}
