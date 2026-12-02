use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RecoveryRecord {
    pub id: String,
    pub operation: RecoveryOperation,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(tag = "kind", rename_all = "camelCase")]
pub enum RecoveryOperation {
    ServerDirectoryMigration {
        server_id: String,
        legacy_directory_name: String,
        stage: DirectoryMigrationStage,
    },
    ServerJarReplacement {
        server_id: String,
        source_version: String,
        target_version: String,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        source_software: Option<String>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        target_software: Option<String>,
        stage: ServerJarReplacementStage,
        rollback_file_name: String,
        staging_file_name: String,
        had_previous: bool,
        sha256: String,
    },
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum DirectoryMigrationStage {
    Prepared,
    DirectoryCopied,
    DirectoryMoved,
    RegistryUpdated,
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum ServerJarReplacementStage {
    Prepared,
    PreviousJarStaged,
    NewJarInstalled,
    RegistryUpdated,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn migration_stages_round_trip_on_disk() {
        let temp = tempfile::tempdir().unwrap();
        for stage in [
            DirectoryMigrationStage::Prepared,
            DirectoryMigrationStage::DirectoryCopied,
            DirectoryMigrationStage::DirectoryMoved,
            DirectoryMigrationStage::RegistryUpdated,
        ] {
            let record = RecoveryRecord {
                id: "日本語".into(),
                operation: RecoveryOperation::ServerDirectoryMigration {
                    server_id: "s".into(),
                    legacy_directory_name: "legacy".into(),
                    stage,
                },
            };
            let path = temp.path().join("record.json");
            let value = serde_json::to_value(&record).unwrap();
            std::fs::write(&path, serde_json::to_vec(&record).unwrap()).unwrap();
            let loaded: RecoveryRecord =
                serde_json::from_slice(&std::fs::read(path).unwrap()).unwrap();
            assert_eq!(serde_json::to_value(loaded).unwrap(), value);
            assert_eq!(value["operation"]["kind"], "serverDirectoryMigration");
        }
    }

    #[test]
    fn jar_stages_and_optional_software_round_trip() {
        for stage in [
            ServerJarReplacementStage::Prepared,
            ServerJarReplacementStage::PreviousJarStaged,
            ServerJarReplacementStage::NewJarInstalled,
            ServerJarReplacementStage::RegistryUpdated,
        ] {
            for software in [None, Some("Paper".to_string())] {
                let record = RecoveryRecord {
                    id: "id".into(),
                    operation: RecoveryOperation::ServerJarReplacement {
                        server_id: "s".into(),
                        source_version: "1".into(),
                        target_version: "2".into(),
                        source_software: software.clone(),
                        target_software: software.clone(),
                        stage,
                        rollback_file_name: "old.jar".into(),
                        staging_file_name: "new.jar".into(),
                        had_previous: true,
                        sha256: "abc".into(),
                    },
                };
                let value = serde_json::to_value(record).unwrap();
                assert_eq!(
                    value["operation"].get("source_software").is_some(),
                    software.is_some()
                );
                let loaded: RecoveryRecord = serde_json::from_value(value.clone()).unwrap();
                assert_eq!(serde_json::to_value(loaded).unwrap(), value);
            }
        }
    }

    #[test]
    fn malformed_records_are_rejected() {
        for json in [
            r#"{}"#,
            r#"{"id":"x","operation":{"kind":"unknown"}}"#,
            r#"{"id":"x","operation":{"kind":"serverDirectoryMigration","server_id":"s","legacy_directory_name":"x","stage":"unknown"}}"#,
        ] {
            assert!(serde_json::from_str::<RecoveryRecord>(json).is_err());
        }
    }
}
