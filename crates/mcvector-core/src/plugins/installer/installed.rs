//! Installed artifact inventory, origin tracking, and sequential updates.
use super::*;
use crate::operations::{OperationKind, ServerOperationManager};
use futures_util::{stream, StreamExt};
use std::{future::Future, io::Read};

/// Update lookups in flight at once; each one is a network request or two.
const CONCURRENT_LOOKUPS: usize = 4;

const ORIGINS: &str = ".mcvector-plugin-origins.json";

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct ArtifactOrigin {
    pub project: ProjectRef,
    pub version: String,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub(super) struct VerifiedOrigin {
    pub origin: ArtifactOrigin,
    pub version_key: String,
    pub sha256: String,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum UpdateStatus {
    Local,
    UpToDate,
    Available { version: String },
    Unknown,
}

#[derive(Clone, Debug)]
pub struct InstalledArtifact {
    pub file_name: String,
    pub enabled: bool,
    pub origin: Option<ArtifactOrigin>,
    pub update: UpdateStatus,
}

#[derive(Clone, Debug)]
pub struct BulkProgress {
    pub completed: u32,
    pub total: u32,
    pub file_name: String,
}

#[derive(Clone, Debug)]
pub struct BulkOutcome {
    pub items: Vec<BulkItem>,
    pub cancelled: bool,
}

#[derive(Clone, Debug)]
pub struct BulkItem {
    pub file_name: String,
    pub result: BulkItemResult,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum BulkItemResult {
    Updated { installed_file_names: Vec<String> },
    Skipped { reason: BulkSkipReason },
    Failed { error: String },
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BulkSkipReason {
    Local,
    UpToDate,
    CompatibilityUnknown,
    ConfirmationRequired,
    ExternalDownload,
    UnverifiedDownload,
    AlreadyUpdated,
}

fn enabled(name: &str) -> bool {
    !name.to_ascii_lowercase().ends_with(".disabled")
}

// Keep the original case because case-sensitive volumes can contain separate
// artifacts whose names differ only by case. Toggle preserves this key.
fn origin_key(name: &str) -> &str {
    if enabled(name) {
        name
    } else {
        &name[..name.len() - ".disabled".len()]
    }
}

fn origins(directory: &Path) -> Result<BTreeMap<String, VerifiedOrigin>, String> {
    let path = directory.join(ORIGINS);
    if !regular_file(&path)? {
        return Ok(BTreeMap::new());
    }
    let mut bytes = Vec::new();
    fs::File::open(path)
        .map_err(io)?
        .take(crate::managed_files::MAX_TEXT_BYTES + 1)
        .read_to_end(&mut bytes)
        .map_err(io)?;
    if bytes.len() as u64 > crate::managed_files::MAX_TEXT_BYTES {
        return Err("Plugin origin metadata exceeds the size limit".into());
    }
    serde_json::from_slice(&bytes)
        .map_err(|error| format!("Invalid plugin origin metadata: {error}"))
}

fn write_origins(
    directory: &Path,
    origins: &BTreeMap<String, VerifiedOrigin>,
) -> Result<(), String> {
    let bytes = serde_json::to_vec(origins).map_err(|error| error.to_string())?;
    crate::managed_files::atomic_write(&directory.join(ORIGINS), &bytes)
        .map_err(|error| error.to_string())?;
    transaction::sync_directory(directory)
}

pub(super) fn remove_origin(directory: &Path, name: &str) -> Result<(), String> {
    let mut entries = origins(directory)?;
    if entries.remove(origin_key(name)).is_some() {
        write_origins(directory, &entries)?;
    }
    Ok(())
}

/// Replay publication from a committed journal. If a user has subsequently
/// replaced a destination, the recorded hash cannot authorize updating it.
pub(super) fn publish_origins<'a>(
    directory: &Path,
    changes: impl Iterator<Item = (&'a str, Option<&'a str>, &'a VerifiedOrigin)>,
) -> Result<(), String> {
    let mut changes = changes.peekable();
    if changes.peek().is_none() {
        return Ok(());
    }
    let mut entries = origins(directory)?;
    for (name, original, origin) in changes {
        if let Some(original) = original {
            entries.remove(origin_key(original));
        }
        entries.insert(origin_key(name).to_owned(), origin.clone());
    }
    write_origins(directory, &entries)
}

fn inventory(directory: &Path) -> Result<Vec<(String, Option<VerifiedOrigin>)>, String> {
    let origins = origins(directory)?;
    let mut items = Vec::new();
    for entry in directory_entries(directory)? {
        let Some(name) = entry.file_name().into_string().ok() else {
            continue;
        };
        if basename(&name).is_err() || !origin_key(&name).to_ascii_lowercase().ends_with(".jar") {
            continue;
        }
        let metadata = match entry.metadata() {
            Ok(metadata) => metadata,
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => continue,
            Err(error) => return Err(io(error)),
        };
        if !metadata.is_file() || is_link(&metadata) {
            continue;
        }
        let origin = match origins.get(origin_key(&name)) {
            Some(origin) if file_sha256(&entry.path())? == origin.sha256 => Some(origin.clone()),
            _ => None,
        };
        items.push((name, origin));
    }
    items.sort_by_cached_key(|(name, _)| (name.to_ascii_lowercase(), name.clone()));
    Ok(items)
}

async fn load_inventory(
    app_data: &Path,
    registry: &ServerRegistry,
    server_id: &str,
) -> Result<(MinecraftServer, Vec<(String, Option<VerifiedOrigin>)>), String> {
    let registry = registry.clone();
    let app_data = app_data.to_owned();
    let server_id = server_id.to_owned();
    blocking(move || {
        let profile = server(&registry, &server_id)?;
        recover_profile(&app_data, &profile)?;
        let (directory, _) = directory(&app_data, &profile)?;
        Ok((profile, inventory(&directory)?))
    })
    .await
}

fn compare_version(origin: &VerifiedOrigin, key: String, version: &str) -> UpdateStatus {
    if key == origin.version_key {
        return UpdateStatus::UpToDate;
    }
    UpdateStatus::Available {
        version: version.to_owned(),
    }
}

async fn lookup_update(
    origin: &VerifiedOrigin,
    profile: &MinecraftServer,
) -> Result<UpdateStatus, String> {
    let (key, version) = match &origin.origin.project {
        ProjectRef::Modrinth { project_id } => {
            let (loader, _) = loader(&profile.software)?;
            let version =
                modrinth::compatible_version(project_id, loader, &profile.version).await?;
            if version.is_null() {
                return Ok(UpdateStatus::Unknown);
            }
            let id = text(&version, "id");
            let version = modrinth::install_version(id).await?;
            if text(&version, "projectId") != project_id
                || !strings(&version["gameVersions"]).contains(&profile.version)
                || !strings(&version["loaders"])
                    .iter()
                    .any(|value| value == loader)
            {
                return Ok(UpdateStatus::Unknown);
            }
            (
                format!("modrinth:{project_id}:{id}"),
                text(&version, "versionName").to_owned(),
            )
        }
        ProjectRef::Hangar { owner, slug } => {
            let value =
                hangar::resolve_download(owner, slug, &profile.software, &profile.version).await?;
            if value["compatible"].as_bool() != Some(true) {
                return Ok(UpdateStatus::Unknown);
            }
            let version = text(&value, "versionName");
            (
                format!("hangar:{owner}/{slug}:{version}"),
                version.to_owned(),
            )
        }
        ProjectRef::Spiget { resource_id } => {
            let value = spiget::install_resource(*resource_id, &profile.version).await?;
            let Some(id) = value["versionId"].as_u64() else {
                return Ok(UpdateStatus::Unknown);
            };
            if text(&value, "compatibility") != "compatible" {
                return Ok(UpdateStatus::Unknown);
            }
            (
                format!("spiget:{resource_id}:{id}"),
                text(&value, "versionName").to_owned(),
            )
        }
    };
    Ok(compare_version(origin, key, &version))
}

fn skip(reason: BulkSkipReason) -> BulkItemResult {
    BulkItemResult::Skipped { reason }
}

async fn installed_with<Lookup, Status>(
    app_data: &Path,
    registry: &ServerRegistry,
    operations: &ServerOperationManager,
    server_id: &str,
    lookup: Lookup,
) -> Result<Vec<InstalledArtifact>, String>
where
    Lookup: Fn(VerifiedOrigin, MinecraftServer) -> Status,
    Status: Future<Output = UpdateStatus>,
{
    let guard = operations
        .acquire(server_id, OperationKind::ArtifactInstall)
        .await?;
    let (profile, inventory) = load_inventory(app_data, registry, server_id).await?;
    drop(guard);

    // Built one by one, run a few at a time, returned in the folder's order.
    let mut lookups = Vec::with_capacity(inventory.len());
    for (file_name, origin) in inventory {
        let status = origin.clone().map(|origin| lookup(origin, profile.clone()));
        lookups.push(async move {
            InstalledArtifact {
                enabled: enabled(&file_name),
                file_name,
                origin: origin.map(|value| value.origin),
                update: match status {
                    Some(status) => status.await,
                    None => UpdateStatus::Local,
                },
            }
        });
    }
    Ok(stream::iter(lookups)
        .buffered(CONCURRENT_LOOKUPS)
        .collect()
        .await)
}

impl PluginInstaller {
    /// The server's lock is held only while its folder is read. Starting, stopping
    /// and saving wait for the same lock, so they never wait for the update lookups.
    /// The files can change during those: the result describes the folder as read.
    pub async fn installed(
        &self,
        app_data: &Path,
        registry: &ServerRegistry,
        operations: &ServerOperationManager,
        server_id: &str,
        check_updates: bool,
    ) -> Result<Vec<InstalledArtifact>, String> {
        installed_with(
            app_data,
            registry,
            operations,
            server_id,
            |origin, profile| async move {
                if check_updates {
                    lookup_update(&origin, &profile)
                        .await
                        .unwrap_or(UpdateStatus::Unknown)
                } else {
                    UpdateStatus::Unknown
                }
            },
        )
        .await
    }

    /// Caller holds the server's ArtifactInstall lock. Only complete artifact
    /// transactions are reported as updated, with cancellation between items.
    pub async fn bulk_update(
        &self,
        app_data: &Path,
        registry: &ServerRegistry,
        server_id: &str,
        allow_unverified: bool,
        cancel: &CancelFlag,
        mut report: impl FnMut(BulkProgress),
    ) -> Result<BulkOutcome, String> {
        if cancel.is_cancelled() {
            return Ok(BulkOutcome {
                items: Vec::new(),
                cancelled: true,
            });
        }
        let (profile, inventory) = load_inventory(app_data, registry, server_id).await?;
        let total = u32::try_from(inventory.len()).map_err(|_| "Too many installed plugins")?;
        let mut items = Vec::with_capacity(inventory.len());
        for (completed, (file_name, origin)) in (0..total).zip(inventory) {
            if cancel.is_cancelled() {
                break;
            }
            report(BulkProgress {
                completed,
                total,
                file_name: file_name.clone(),
            });
            let result = match origin {
                Some(origin) => self
                    .update_one(
                        app_data,
                        registry,
                        &profile,
                        &file_name,
                        origin,
                        allow_unverified,
                    )
                    .await
                    .unwrap_or_else(|error| BulkItemResult::Failed { error }),
                None => skip(BulkSkipReason::Local),
            };
            report(BulkProgress {
                completed: completed + 1,
                total,
                file_name: file_name.clone(),
            });
            items.push(BulkItem { file_name, result });
        }
        Ok(BulkOutcome {
            cancelled: items.len() < total as usize && cancel.is_cancelled(),
            items,
        })
    }

    async fn update_one(
        &self,
        app_data: &Path,
        registry: &ServerRegistry,
        profile: &MinecraftServer,
        file_name: &str,
        origin: VerifiedOrigin,
        allow_unverified: bool,
    ) -> Result<BulkItemResult, String> {
        match lookup_update(&origin, profile).await? {
            UpdateStatus::Local => return Ok(skip(BulkSkipReason::Local)),
            UpdateStatus::UpToDate => return Ok(skip(BulkSkipReason::UpToDate)),
            UpdateStatus::Unknown => return Ok(skip(BulkSkipReason::CompatibilityUnknown)),
            UpdateStatus::Available { .. } => {}
        }
        let preview = self
            .prepare_replacement(
                app_data,
                registry,
                "",
                PrepareRequest {
                    server_id: profile.id.clone(),
                    project: origin.origin.project,
                    version_id: None,
                    replace_file_name: Some(file_name.to_owned()),
                },
                Some(&origin.sha256),
            )
            .await?;
        let reason = match preview.policy(allow_unverified) {
            InstallPolicy::ExternalDownload => Some(BulkSkipReason::ExternalDownload),
            InstallPolicy::UnverifiedBlocked => Some(BulkSkipReason::UnverifiedDownload),
            InstallPolicy::IncompletePreview
            | InstallPolicy::Incompatible
            | InstallPolicy::Confirm {
                unknown_compatibility: true,
                ..
            } => Some(BulkSkipReason::CompatibilityUnknown),
            InstallPolicy::Confirm { .. } if !preview.missing_dependency_ids.is_empty() => {
                Some(BulkSkipReason::ConfirmationRequired)
            }
            InstallPolicy::Confirm { .. }
                if preview
                    .artifacts
                    .iter()
                    .any(|item| !item.dependency && item.id == origin.version_key) =>
            {
                Some(BulkSkipReason::AlreadyUpdated)
            }
            InstallPolicy::Confirm { .. } => None,
        };
        if let Some(reason) = reason {
            if let Some(token) = preview.token {
                self.plans
                    .lock()
                    .map_err(|_| "Plugin plan lock poisoned")?
                    .remove(&token);
            }
            return Ok(skip(reason));
        }
        let token = preview.token.ok_or("Missing update plan")?;
        let installed = self
            .execute(
                app_data,
                registry,
                ExecuteRequest {
                    token,
                    confirmed_dependency_ids: Vec::new(),
                },
                allow_unverified,
                |_| {},
                None,
            )
            .await?;
        Ok(BulkItemResult::Updated {
            installed_file_names: installed.installed_file_names,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn server_fixture() -> (tempfile::TempDir, ServerRegistry, MinecraftServer, PathBuf) {
        let app_data = tempfile::tempdir().expect("temporary app data directory");
        let server_root = app_data.path().join("servers/s1");
        fs::create_dir_all(&server_root).expect("create managed server root");
        let server: MinecraftServer = serde_json::from_value(serde_json::json!({
            "id": "s1",
            "name": "Server",
            "software": "paper",
            "version": "1.21.4",
            "path": server_root,
            "port": 25565,
            "memory": 2048
        }))
        .expect("valid server profile");
        let registry = ServerRegistry::open(app_data.path()).expect("open server registry");
        registry.add_server(&server).expect("register server");
        let (plugins, _) = directory(app_data.path(), &server).expect("resolve plugins directory");
        fs::create_dir(&plugins).expect("create plugins directory");
        (app_data, registry, server, plugins)
    }

    fn verified_origin(file_name: &str, version_key: &str, sha256: &str) -> VerifiedOrigin {
        VerifiedOrigin {
            origin: ArtifactOrigin {
                project: ProjectRef::Modrinth {
                    project_id: format!("project-{file_name}"),
                },
                version: "1.0".into(),
            },
            version_key: version_key.into(),
            sha256: sha256.into(),
        }
    }

    #[test]
    fn inventory_keeps_only_regular_jars_and_drops_symlinks() {
        let (_app_data, _registry, _server, plugins) = server_fixture();
        fs::write(plugins.join("Zulu.jar"), b"zulu").expect("write jar");
        fs::write(plugins.join("alpha.jar.disabled"), b"alpha").expect("write disabled jar");
        fs::write(plugins.join("readme.txt"), b"text").expect("write non-jar");
        fs::create_dir(plugins.join("directory.jar")).expect("create jar-named directory");

        #[cfg(unix)]
        {
            use std::os::unix::fs::symlink;
            let outside = plugins.parent().unwrap().join("outside.jar");
            fs::write(&outside, b"outside").expect("write outside file");
            symlink(&outside, plugins.join("linked.jar")).expect("create jar symlink");
        }

        let items = inventory(&plugins).expect("read inventory");
        let names: Vec<_> = items.into_iter().map(|(name, _)| name).collect();
        assert_eq!(names, ["alpha.jar.disabled", "Zulu.jar"]);
    }

    #[tokio::test(flavor = "current_thread")]
    async fn installed_inventory_preserves_matching_origins_and_demotes_stale_hashes() {
        let (app_data, registry, server, plugins) = server_fixture();
        fs::write(plugins.join("tracked.jar"), b"tracked bytes").expect("write tracked jar");
        fs::write(plugins.join("stale.jar.disabled"), b"changed bytes").expect("write stale jar");
        fs::write(plugins.join("local.jar"), b"local bytes").expect("write local jar");
        let entries = BTreeMap::from([
            (
                "tracked.jar".into(),
                verified_origin(
                    "tracked.jar",
                    "modrinth:project-tracked.jar:v1",
                    &file_sha256(&plugins.join("tracked.jar")).unwrap(),
                ),
            ),
            (
                "stale.jar".into(),
                verified_origin("stale.jar", "modrinth:project-stale.jar:v1", "stale-hash"),
            ),
        ]);
        write_origins(&plugins, &entries).expect("persist plugin origins");

        let items = PluginInstaller::default()
            .installed(
                app_data.path(),
                &registry,
                &ServerOperationManager::default(),
                &server.id,
                false,
            )
            .await
            .expect("load installed inventory");

        assert_eq!(
            items
                .iter()
                .map(|item| item.file_name.as_str())
                .collect::<Vec<_>>(),
            ["local.jar", "stale.jar.disabled", "tracked.jar"]
        );
        let local = &items[0];
        assert!(local.enabled);
        assert!(local.origin.is_none());
        assert_eq!(local.update, UpdateStatus::Local);

        let stale = &items[1];
        assert!(!stale.enabled);
        assert!(stale.origin.is_none());
        assert_eq!(stale.update, UpdateStatus::Local);

        let tracked = &items[2];
        assert!(tracked.enabled);
        assert!(tracked.origin.is_some());
        assert_eq!(tracked.update, UpdateStatus::Unknown);
    }

    #[tokio::test(flavor = "current_thread")]
    async fn update_lookups_run_together_without_the_servers_lock() {
        let (app_data, registry, server, plugins) = server_fixture();
        let names = ["a.jar", "b.jar", "c.jar.disabled"];
        let mut entries = BTreeMap::new();
        for name in names {
            fs::write(plugins.join(name), name).expect("write jar");
            let sha256 = file_sha256(&plugins.join(name)).unwrap();
            entries.insert(
                origin_key(name).to_owned(),
                verified_origin(name, "modrinth:p:v1", &sha256),
            );
        }
        write_origins(&plugins, &entries).expect("persist plugin origins");
        let operations = ServerOperationManager::default();
        // Every lookup waits for the others, so one after another would never end.
        let together = tokio::sync::Barrier::new(names.len());

        let items = tokio::time::timeout(
            std::time::Duration::from_secs(5),
            installed_with(
                app_data.path(),
                &registry,
                &operations,
                &server.id,
                |origin, _| {
                    let (operations, together, id) = (&operations, &together, &server.id);
                    async move {
                        // What starting the server does.
                        drop(operations.acquire(id, OperationKind::Start).await.unwrap());
                        together.wait().await;
                        let ProjectRef::Modrinth { project_id } = origin.origin.project else {
                            panic!("a Modrinth project");
                        };
                        UpdateStatus::Available {
                            version: project_id,
                        }
                    }
                },
            ),
        )
        .await
        .expect("the lookups wait for the lock or for each other")
        .expect("load installed inventory");

        // Each status belongs to its own file, in the folder's order.
        assert_eq!(items.len(), names.len());
        for (item, name) in items.iter().zip(names) {
            assert_eq!(item.file_name, name);
            assert_eq!(
                item.update,
                UpdateStatus::Available {
                    version: format!("project-{name}")
                }
            );
        }
    }

    #[tokio::test(flavor = "current_thread")]
    async fn bulk_update_returns_immediately_when_already_cancelled() {
        let app_data = tempfile::tempdir().expect("temporary app data directory");
        let registry = ServerRegistry::open(app_data.path()).expect("open server registry");
        let cancel = CancelFlag::new();
        cancel.cancel();
        let mut progress = Vec::new();

        let outcome = PluginInstaller::default()
            .bulk_update(
                app_data.path(),
                &registry,
                "missing-server",
                false,
                &cancel,
                |event| progress.push(event),
            )
            .await
            .expect("pre-cancelled update should not load the registry");

        assert!(outcome.cancelled);
        assert!(outcome.items.is_empty());
        assert!(progress.is_empty());
    }

    #[test]
    fn disabled_origin_keys_preserve_case_and_only_remove_the_suffix() {
        assert!(enabled("Plugin.JAR"));
        assert!(!enabled("Plugin.JAR.DISABLED"));
        assert_eq!(origin_key("Plugin.JAR.DISABLED"), "Plugin.JAR");
        assert_eq!(origin_key("Plugin.jar"), "Plugin.jar");
    }

    #[test]
    fn origin_metadata_rejects_malformed_and_oversized_files() {
        let directory = tempfile::tempdir().expect("temporary plugin directory");
        fs::write(directory.path().join(ORIGINS), b"not json").expect("write malformed data");
        assert!(origins(directory.path())
            .unwrap_err()
            .contains("Invalid plugin origin metadata"));

        fs::write(
            directory.path().join(ORIGINS),
            vec![b' '; crate::managed_files::MAX_TEXT_BYTES as usize + 1],
        )
        .expect("write oversized metadata");
        assert!(origins(directory.path())
            .unwrap_err()
            .contains("exceeds the size limit"));
    }
}
