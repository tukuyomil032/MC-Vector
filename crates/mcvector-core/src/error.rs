//! Structured core errors (NAT-005 / API-003).
//!
//! Every failure surfaced by `mcvector-core` is a [`CoreError`]: a stable
//! [`CoreErrorCode`], a human-readable message, and a `retryable` flag. The
//! Swift UI localizes errors through [`CoreErrorCode::localization_key`], so
//! the code strings are a cross-language contract.
//!
//! Rules for this module:
//!
//! - Messages must never contain secrets, absolute local paths (for example
//!   `/Users/<name>/...`), or backtraces. Messages are plain English and may
//!   be shown to users or written to logs.
//! - Codes are `<domain>.<reason>` in snake_case.
//! - A new code must be added to the [`CoreErrorCode`] enum AND to
//!   [`CoreErrorCode::ALL`]. The unit tests fail if the two disagree.

use std::fmt;

/// Stable identifiers for every core failure. The string form (see
/// [`CoreErrorCode::as_str`]) is what crosses the FFI boundary.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum CoreErrorCode {
    /// Another MC-Vector instance holds the lock. Retryable once that app quits.
    LockHeldByOther,
    /// The lock file could not be opened or locked (for example, permissions).
    LockUnavailable,
    /// The platform application-data directory could not be resolved.
    PathAppDataUnavailable,
    /// The operation was cancelled by the caller.
    OperationCancelled,
    /// An unexpected failure with no more specific code.
    InternalUnknown,
    /// Data was requested before the core took the instance lock and opened the registry.
    CoreNotStarted,
    /// The server registry database could not be opened or migrated.
    RegistryOpenFailed,
    /// The server registry could not be read.
    RegistryReadFailed,
    /// The operation needs the server to be stopped.
    ServerRunning,
    /// A server management operation (clone, delete, template) failed.
    ServerOperationFailed,
    /// The shared config.json could not be read or written.
    ConfigWriteFailed,
    /// The server name is empty, too long, or uses unsupported characters.
    ServerInvalidName,
    /// The server port is outside 1–65535.
    ServerInvalidPort,
    /// The server memory is outside 1–1024 GB.
    ServerInvalidMemory,
    /// Another server setting (software, version, schedule…) is invalid.
    ServerInvalidRequest,
    /// A download or provider request failed on the network.
    DownloadNetworkFailed,
    /// Downloaded bytes did not match the provider's checksum or size.
    DownloadChecksumMismatch,
    /// A download is larger than the allowed size.
    DownloadTooLarge,
    /// The provider's download information could not be read.
    DownloadUnavailable,
    /// The folder to import has too many files, is too large, or is nested too deeply.
    ImportTooLarge,
    /// The folder to import is not a real folder, contains links, or changed while importing.
    ImportInvalidFolder,
    /// Importing the folder took longer than the time limit.
    ImportTimedOut,
    /// The picked folder is no longer available; pick it again.
    ImportSessionExpired,
    /// The Minecraft EULA must be accepted before the server starts.
    ServerEulaRequired,
    /// The configured Java executable cannot be used.
    ServerJavaInvalid,
    /// Too many servers are running at once.
    ServerLimitReached,
    /// The server is not running.
    ServerNotRunning,
    /// The console command is empty, too long, multi-line, or sent too quickly.
    ServerCommandRejected,
    /// An item with the same name already exists.
    FilesAlreadyExists,
    /// The file is too large to open or save.
    FilesTooLarge,
    /// The file is not UTF-8 text.
    FilesNotText,
    /// The name is empty or uses unsupported characters.
    FilesInvalidName,
    /// A registered server profile could not be found.
    ServerNotFound,
    /// A server's stored path does not point to its managed directory.
    ServerUnmanaged,
    /// The server.properties file does not exist.
    PropertiesMissing,
    /// The server.properties file contains malformed entries.
    PropertiesMalformed,
    /// A server.properties key or value is invalid.
    PropertiesInvalid,
    /// The server.properties file could not be read or written.
    PropertiesIo,
    /// A player name is invalid.
    PlayerInvalidName,
    /// A banned IP address is invalid.
    PlayerInvalidIp,
    /// A player list path is not a regular file.
    PlayerInvalidFile,
    /// A player list file exceeds the supported size.
    PlayerListTooLarge,
    /// A player list file contains malformed JSON.
    PlayerMalformedList,
    /// A player list file could not be read or written.
    PlayerIo,
    /// A requested server settings profile could not be found.
    ServerSettingsNotFound,
    /// The registered server settings path is outside the managed server root.
    ServerSettingsUnmanaged,
    /// The server settings name is invalid.
    ServerSettingsInvalidName,
    /// The server settings port is outside 1–65535.
    ServerSettingsInvalidPort,
    /// The server settings memory is outside the supported range.
    ServerSettingsInvalidMemory,
    /// A server settings field is invalid.
    ServerSettingsInvalidRequest,
    /// Server settings files could not be read or written.
    ServerSettingsIo,
    /// The server registry could not be updated with server settings.
    ServerSettingsRegistry,
    /// The requested backup name is invalid.
    BackupInvalidName,
    /// The requested backup does not exist in the managed backup catalog.
    BackupNotFound,
    /// The backup archive is corrupt or fails integrity validation.
    BackupCorruptArchive,
    /// The backup catalog could not be read or written.
    BackupCatalogFailed,
    /// A backup could not be restored safely.
    BackupRestoreFailed,
    /// A backup source is invalid or has no files to archive.
    BackupInvalidSource,
    /// A backup filesystem operation failed.
    BackupIo,
    /// Catalog or project metadata could not be loaded.
    PluginCatalogFailed,
    /// The plugin operation has invalid input.
    PluginInvalidRequest,
    /// The installer could not complete the requested transaction.
    PluginInstallFailed,
    /// The caller needs to prepare a fresh install plan.
    PluginSessionExpired,
    /// Installed files or origin metadata could not be read or written.
    PluginIo,
    /// The plugin is incompatible with the server profile.
    PluginIncompatible,
    /// A checksum is missing and unverified downloads are disabled.
    PluginUnverifiedBlocked,
    /// The provider or download source failed validation.
    PluginSourceRejected,
    /// The installation destination failed validation.
    PluginDestinationRejected,
    /// A Java major version or path is malformed.
    JavaInvalidRequest,
    /// A running server uses the Java runtime; stop it first.
    JavaInUse,
    /// A runtime for the same major version is already installed by MC-Vector.
    JavaDuplicate,
    /// No Java download exists for this operating system or CPU.
    JavaUnsupportedPlatform,
    /// The picked file is not an acceptable java executable.
    JavaInvalidExecutable,
    /// The runtime did not report its version.
    JavaProbeFailed,
    /// The Java archive is unsafe or malformed.
    JavaArchiveInvalid,
    /// The saved Java runtime list is malformed; it was left untouched.
    JavaRegistryInvalid,
    /// Installing or removing a Java runtime failed on disk.
    JavaInstallFailed,
    /// The server software cannot be upgraded automatically.
    ServerJarUnsupported,
    /// The provider has no downloadable build for the requested version.
    ServerJarNotAvailable,
    /// The provider publishes no checksum, so the jar is not installed.
    ServerJarUnverified,
    /// The upgrade plan expired or was already used; prepare it again.
    ServerJarPlanExpired,
    /// The server's software or version changed after the plan was made.
    ServerJarProfileChanged,
    /// The new server jar could not be installed; the previous jar was kept.
    ServerJarInstallFailed,
    /// The requested upgrade target is invalid (for example, not newer).
    ServerJarInvalidRequest,
    /// Server software and version can only be changed through the JAR workflow.
    ServerVersionLocked,
    /// The proxy network request is invalid.
    ProxyInvalidRequest,
    /// The proxy port must be between 1 and 65535.
    ProxyInvalidPort,
    /// There are not enough backend ports available for the requested servers.
    ProxyPortExhausted,
    /// A proxy server cannot be configured as a backend.
    ProxyBackendIsProxy,
    /// The ngrok tunnel request is invalid (protocol, port or server).
    NgrokInvalidRequest,
    /// No ngrok auth token is saved; add one first.
    NgrokTokenMissing,
    /// The ngrok auth token is blank, too long, or contains control characters.
    NgrokTokenInvalid,
    /// The credential store refused access to the ngrok token (denied or locked).
    NgrokTokenAccessDenied,
    /// The ngrok token could not be saved to or read from the credential store.
    NgrokTokenStoreFailed,
    /// The ngrok binary is not installed yet.
    NgrokNotInstalled,
    /// The ngrok binary in the managed folder is a link, not a file, or not executable.
    NgrokBinaryInvalid,
    /// No ngrok tunnel is running.
    NgrokNotRunning,
    /// The ngrok process could not be started.
    NgrokStartFailed,
    /// The running ngrok process did not stop in time; the tunnel may still be up.
    NgrokStopFailed,
    /// The app is quitting, so no new ngrok tunnel is started.
    NgrokShuttingDown,
    /// The ngrok download URL or host is not an approved HTTPS source.
    NgrokDownloadRejected,
    /// The ngrok archive is unsafe, malformed, or exceeds its limits.
    NgrokArchiveInvalid,
    /// The ngrok binary could not be staged or installed; the previous binary was kept.
    NgrokInstallFailed,
    /// A provider version selected for a plugin is no longer available.
    PluginVersionNotFound,
}

impl CoreErrorCode {
    /// Every variant, in declaration order.
    pub const ALL: &'static [CoreErrorCode] = &[
        CoreErrorCode::LockHeldByOther,
        CoreErrorCode::LockUnavailable,
        CoreErrorCode::PathAppDataUnavailable,
        CoreErrorCode::OperationCancelled,
        CoreErrorCode::InternalUnknown,
        CoreErrorCode::CoreNotStarted,
        CoreErrorCode::RegistryOpenFailed,
        CoreErrorCode::RegistryReadFailed,
        CoreErrorCode::ServerRunning,
        CoreErrorCode::ServerOperationFailed,
        CoreErrorCode::ConfigWriteFailed,
        CoreErrorCode::ServerInvalidName,
        CoreErrorCode::ServerInvalidPort,
        CoreErrorCode::ServerInvalidMemory,
        CoreErrorCode::ServerInvalidRequest,
        CoreErrorCode::DownloadNetworkFailed,
        CoreErrorCode::DownloadChecksumMismatch,
        CoreErrorCode::DownloadTooLarge,
        CoreErrorCode::DownloadUnavailable,
        CoreErrorCode::ImportTooLarge,
        CoreErrorCode::ImportInvalidFolder,
        CoreErrorCode::ImportTimedOut,
        CoreErrorCode::ImportSessionExpired,
        CoreErrorCode::ServerEulaRequired,
        CoreErrorCode::ServerJavaInvalid,
        CoreErrorCode::ServerLimitReached,
        CoreErrorCode::ServerNotRunning,
        CoreErrorCode::ServerCommandRejected,
        CoreErrorCode::FilesAlreadyExists,
        CoreErrorCode::FilesTooLarge,
        CoreErrorCode::FilesNotText,
        CoreErrorCode::FilesInvalidName,
        CoreErrorCode::ServerNotFound,
        CoreErrorCode::ServerUnmanaged,
        CoreErrorCode::PropertiesMissing,
        CoreErrorCode::PropertiesMalformed,
        CoreErrorCode::PropertiesInvalid,
        CoreErrorCode::PropertiesIo,
        CoreErrorCode::PlayerInvalidName,
        CoreErrorCode::PlayerInvalidIp,
        CoreErrorCode::PlayerInvalidFile,
        CoreErrorCode::PlayerListTooLarge,
        CoreErrorCode::PlayerMalformedList,
        CoreErrorCode::PlayerIo,
        CoreErrorCode::ServerSettingsNotFound,
        CoreErrorCode::ServerSettingsUnmanaged,
        CoreErrorCode::ServerSettingsInvalidName,
        CoreErrorCode::ServerSettingsInvalidPort,
        CoreErrorCode::ServerSettingsInvalidMemory,
        CoreErrorCode::ServerSettingsInvalidRequest,
        CoreErrorCode::ServerSettingsIo,
        CoreErrorCode::ServerSettingsRegistry,
        CoreErrorCode::BackupInvalidName,
        CoreErrorCode::BackupNotFound,
        CoreErrorCode::BackupCorruptArchive,
        CoreErrorCode::BackupCatalogFailed,
        CoreErrorCode::BackupRestoreFailed,
        CoreErrorCode::BackupInvalidSource,
        CoreErrorCode::BackupIo,
        CoreErrorCode::PluginCatalogFailed,
        CoreErrorCode::PluginInvalidRequest,
        CoreErrorCode::PluginInstallFailed,
        CoreErrorCode::PluginSessionExpired,
        CoreErrorCode::PluginIo,
        CoreErrorCode::PluginIncompatible,
        CoreErrorCode::PluginUnverifiedBlocked,
        CoreErrorCode::PluginSourceRejected,
        CoreErrorCode::PluginDestinationRejected,
        CoreErrorCode::JavaInvalidRequest,
        CoreErrorCode::JavaInUse,
        CoreErrorCode::JavaDuplicate,
        CoreErrorCode::JavaUnsupportedPlatform,
        CoreErrorCode::JavaInvalidExecutable,
        CoreErrorCode::JavaProbeFailed,
        CoreErrorCode::JavaArchiveInvalid,
        CoreErrorCode::JavaRegistryInvalid,
        CoreErrorCode::JavaInstallFailed,
        CoreErrorCode::ServerJarUnsupported,
        CoreErrorCode::ServerJarNotAvailable,
        CoreErrorCode::ServerJarUnverified,
        CoreErrorCode::ServerJarPlanExpired,
        CoreErrorCode::ServerJarProfileChanged,
        CoreErrorCode::ServerJarInstallFailed,
        CoreErrorCode::ServerJarInvalidRequest,
        CoreErrorCode::ServerVersionLocked,
        CoreErrorCode::ProxyInvalidRequest,
        CoreErrorCode::ProxyInvalidPort,
        CoreErrorCode::ProxyPortExhausted,
        CoreErrorCode::ProxyBackendIsProxy,
        CoreErrorCode::NgrokInvalidRequest,
        CoreErrorCode::NgrokTokenMissing,
        CoreErrorCode::NgrokTokenInvalid,
        CoreErrorCode::NgrokTokenAccessDenied,
        CoreErrorCode::NgrokTokenStoreFailed,
        CoreErrorCode::NgrokNotInstalled,
        CoreErrorCode::NgrokBinaryInvalid,
        CoreErrorCode::NgrokNotRunning,
        CoreErrorCode::NgrokStartFailed,
        CoreErrorCode::NgrokStopFailed,
        CoreErrorCode::NgrokShuttingDown,
        CoreErrorCode::NgrokDownloadRejected,
        CoreErrorCode::NgrokArchiveInvalid,
        CoreErrorCode::NgrokInstallFailed,
        CoreErrorCode::PluginVersionNotFound,
    ];

    /// The stable `<domain>.<reason>` string for this code.
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::LockHeldByOther => "lock.held_by_other",
            Self::LockUnavailable => "lock.unavailable",
            Self::PathAppDataUnavailable => "path.app_data_unavailable",
            Self::OperationCancelled => "operation.cancelled",
            Self::InternalUnknown => "internal.unknown",
            Self::CoreNotStarted => "core.not_started",
            Self::RegistryOpenFailed => "registry.open_failed",
            Self::RegistryReadFailed => "registry.read_failed",
            Self::ServerRunning => "server.running",
            Self::ServerOperationFailed => "server.operation_failed",
            Self::ConfigWriteFailed => "config.write_failed",
            Self::ServerInvalidName => "server.invalid_name",
            Self::ServerInvalidPort => "server.invalid_port",
            Self::ServerInvalidMemory => "server.invalid_memory",
            Self::ServerInvalidRequest => "server.invalid_request",
            Self::DownloadNetworkFailed => "download.network_failed",
            Self::DownloadChecksumMismatch => "download.checksum_mismatch",
            Self::DownloadTooLarge => "download.too_large",
            Self::DownloadUnavailable => "download.unavailable",
            Self::ImportTooLarge => "import.too_large",
            Self::ImportInvalidFolder => "import.invalid_folder",
            Self::ImportTimedOut => "import.timed_out",
            Self::ImportSessionExpired => "import.session_expired",
            Self::ServerEulaRequired => "server.eula_required",
            Self::ServerJavaInvalid => "server.java_invalid",
            Self::ServerLimitReached => "server.limit_reached",
            Self::ServerNotRunning => "server.not_running",
            Self::ServerCommandRejected => "server.command_rejected",
            Self::FilesAlreadyExists => "files.already_exists",
            Self::FilesTooLarge => "files.too_large",
            Self::FilesNotText => "files.not_text",
            Self::FilesInvalidName => "files.invalid_name",
            Self::ServerNotFound => "server.not_found",
            Self::ServerUnmanaged => "server.unmanaged",
            Self::PropertiesMissing => "properties.missing",
            Self::PropertiesMalformed => "properties.malformed",
            Self::PropertiesInvalid => "properties.invalid",
            Self::PropertiesIo => "properties.io",
            Self::PlayerInvalidName => "player.invalid_name",
            Self::PlayerInvalidIp => "player.invalid_ip",
            Self::PlayerInvalidFile => "player.invalid_file",
            Self::PlayerListTooLarge => "player.list_too_large",
            Self::PlayerMalformedList => "player.malformed_list",
            Self::PlayerIo => "player.io",
            Self::ServerSettingsNotFound => "server_settings.not_found",
            Self::ServerSettingsUnmanaged => "server_settings.unmanaged",
            Self::ServerSettingsInvalidName => "server_settings.invalid_name",
            Self::ServerSettingsInvalidPort => "server_settings.invalid_port",
            Self::ServerSettingsInvalidMemory => "server_settings.invalid_memory",
            Self::ServerSettingsInvalidRequest => "server_settings.invalid_request",
            Self::ServerSettingsIo => "server_settings.io",
            Self::ServerSettingsRegistry => "server_settings.registry",
            Self::BackupInvalidName => "backup.invalid_name",
            Self::BackupNotFound => "backup.not_found",
            Self::BackupCorruptArchive => "backup.corrupt_archive",
            Self::BackupCatalogFailed => "backup.catalog_failed",
            Self::BackupRestoreFailed => "backup.restore_failed",
            Self::BackupInvalidSource => "backup.invalid_source",
            Self::BackupIo => "backup.io",
            Self::PluginCatalogFailed => "plugin.catalog_failed",
            Self::PluginInvalidRequest => "plugin.invalid_request",
            Self::PluginInstallFailed => "plugin.install_failed",
            Self::PluginSessionExpired => "plugin.session_expired",
            Self::PluginIo => "plugin.io",
            Self::PluginIncompatible => "plugin.incompatible",
            Self::PluginUnverifiedBlocked => "plugin.unverified_blocked",
            Self::PluginSourceRejected => "plugin.source_rejected",
            Self::PluginDestinationRejected => "plugin.destination_rejected",
            Self::JavaInvalidRequest => "java.invalid_request",
            Self::JavaInUse => "java.in_use",
            Self::JavaDuplicate => "java.duplicate",
            Self::JavaUnsupportedPlatform => "java.unsupported_platform",
            Self::JavaInvalidExecutable => "java.invalid_executable",
            Self::JavaProbeFailed => "java.probe_failed",
            Self::JavaArchiveInvalid => "java.archive_invalid",
            Self::JavaRegistryInvalid => "java.registry_invalid",
            Self::JavaInstallFailed => "java.install_failed",
            Self::ServerJarUnsupported => "server_jar.unsupported",
            Self::ServerJarNotAvailable => "server_jar.not_available",
            Self::ServerJarUnverified => "server_jar.unverified",
            Self::ServerJarPlanExpired => "server_jar.plan_expired",
            Self::ServerJarProfileChanged => "server_jar.profile_changed",
            Self::ServerJarInstallFailed => "server_jar.install_failed",
            Self::ServerJarInvalidRequest => "server_jar.invalid_request",
            Self::ServerVersionLocked => "server.version_locked",
            Self::ProxyInvalidRequest => "proxy.invalid_request",
            Self::ProxyInvalidPort => "proxy.invalid_port",
            Self::ProxyPortExhausted => "proxy.port_exhausted",
            Self::ProxyBackendIsProxy => "proxy.backend_is_proxy",
            Self::NgrokInvalidRequest => "ngrok.invalid_request",
            Self::NgrokTokenMissing => "ngrok.token_missing",
            Self::NgrokTokenInvalid => "ngrok.token_invalid",
            Self::NgrokTokenAccessDenied => "ngrok.token_access_denied",
            Self::NgrokTokenStoreFailed => "ngrok.token_store_failed",
            Self::NgrokNotInstalled => "ngrok.not_installed",
            Self::NgrokBinaryInvalid => "ngrok.binary_invalid",
            Self::NgrokNotRunning => "ngrok.not_running",
            Self::NgrokStartFailed => "ngrok.start_failed",
            Self::NgrokStopFailed => "ngrok.stop_failed",
            Self::NgrokShuttingDown => "ngrok.shutting_down",
            Self::NgrokDownloadRejected => "ngrok.download_rejected",
            Self::NgrokArchiveInvalid => "ngrok.archive_invalid",
            Self::NgrokInstallFailed => "ngrok.install_failed",
            Self::PluginVersionNotFound => "plugin.version_not_found",
        }
    }

    /// Inverse of [`CoreErrorCode::as_str`]. Returns `None` for unknown strings.
    pub fn parse(code: &str) -> Option<Self> {
        Self::ALL
            .iter()
            .copied()
            .find(|candidate| candidate.as_str() == code)
    }

    /// Whether a failure with this code is worth retrying without changes.
    pub const fn default_retryable(self) -> bool {
        match self {
            Self::LockHeldByOther
            | Self::CoreNotStarted
            | Self::RegistryReadFailed
            | Self::ServerRunning
            | Self::ConfigWriteFailed
            | Self::DownloadNetworkFailed
            | Self::DownloadChecksumMismatch
            | Self::DownloadUnavailable
            | Self::ImportTimedOut
            | Self::ImportSessionExpired
            | Self::ServerEulaRequired
            | Self::ServerLimitReached
            | Self::ServerCommandRejected
            | Self::JavaInUse
            | Self::JavaProbeFailed
            | Self::JavaInstallFailed
            | Self::ServerJarNotAvailable
            | Self::ServerJarPlanExpired
            | Self::ServerJarProfileChanged
            | Self::ServerJarInstallFailed => true,
            Self::LockUnavailable
            | Self::PathAppDataUnavailable
            | Self::OperationCancelled
            | Self::InternalUnknown
            | Self::RegistryOpenFailed
            | Self::ServerOperationFailed
            | Self::ServerInvalidName
            | Self::ServerInvalidPort
            | Self::ServerInvalidMemory
            | Self::ServerInvalidRequest
            | Self::DownloadTooLarge
            | Self::ImportTooLarge
            | Self::ImportInvalidFolder
            | Self::ServerJavaInvalid
            | Self::ServerNotRunning
            | Self::FilesAlreadyExists
            | Self::FilesTooLarge
            | Self::FilesNotText
            | Self::FilesInvalidName
            | Self::ServerNotFound
            | Self::ServerUnmanaged
            | Self::PropertiesMissing
            | Self::PropertiesMalformed
            | Self::PropertiesInvalid
            | Self::PlayerInvalidName
            | Self::PlayerInvalidIp
            | Self::PlayerInvalidFile
            | Self::PlayerListTooLarge
            | Self::PlayerMalformedList
            | Self::ServerSettingsNotFound
            | Self::ServerSettingsUnmanaged
            | Self::ServerSettingsInvalidName
            | Self::ServerSettingsInvalidPort
            | Self::ServerSettingsInvalidMemory
            | Self::ServerSettingsInvalidRequest
            | Self::BackupInvalidName
            | Self::BackupNotFound
            | Self::BackupCorruptArchive
            | Self::BackupRestoreFailed
            | Self::BackupInvalidSource
            | Self::PluginInvalidRequest
            | Self::PluginVersionNotFound
            | Self::PluginIncompatible
            | Self::PluginUnverifiedBlocked
            | Self::PluginSourceRejected
            | Self::PluginDestinationRejected
            | Self::JavaInvalidRequest
            | Self::JavaDuplicate
            | Self::JavaUnsupportedPlatform
            | Self::JavaInvalidExecutable
            | Self::JavaArchiveInvalid
            | Self::JavaRegistryInvalid
            | Self::ServerJarUnsupported
            | Self::ServerJarUnverified
            | Self::ServerJarInvalidRequest
            | Self::ServerVersionLocked
            | Self::ProxyInvalidRequest
            | Self::ProxyInvalidPort
            | Self::ProxyPortExhausted
            | Self::ProxyBackendIsProxy
            | Self::NgrokInvalidRequest
            | Self::NgrokTokenMissing
            | Self::NgrokTokenInvalid
            | Self::NgrokNotInstalled
            | Self::NgrokBinaryInvalid
            | Self::NgrokNotRunning
            | Self::NgrokShuttingDown
            | Self::NgrokDownloadRejected
            | Self::NgrokArchiveInvalid => false,
            Self::NgrokTokenAccessDenied
            | Self::NgrokTokenStoreFailed
            | Self::NgrokStartFailed
            | Self::NgrokStopFailed
            | Self::NgrokInstallFailed => true,
            Self::PropertiesIo
            | Self::PlayerIo
            | Self::ServerSettingsIo
            | Self::ServerSettingsRegistry
            | Self::BackupCatalogFailed
            | Self::BackupIo
            | Self::PluginCatalogFailed
            | Self::PluginInstallFailed
            | Self::PluginSessionExpired
            | Self::PluginIo => true,
        }
    }

    /// Localization key used by the Swift UI, for example
    /// `error.lock.held_by_other`.
    pub fn localization_key(self) -> String {
        format!("error.{}", self.as_str())
    }
}

impl fmt::Display for CoreErrorCode {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.as_str())
    }
}

/// A core failure: a code, a plain-English message, and a retry hint.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CoreError {
    pub code: CoreErrorCode,
    pub message: String,
    pub retryable: bool,
}

impl CoreError {
    /// Creates an error whose `retryable` flag comes from the code's default.
    pub fn new(code: CoreErrorCode, message: impl Into<String>) -> Self {
        Self {
            code,
            message: message.into(),
            retryable: code.default_retryable(),
        }
    }

    /// Overrides the retry hint for this specific failure.
    pub fn with_retryable(self, retryable: bool) -> Self {
        Self { retryable, ..self }
    }

    /// The error used when an operation is cancelled.
    pub fn cancelled() -> Self {
        Self::new(CoreErrorCode::OperationCancelled, "Operation cancelled.")
    }

    /// An unexpected failure with the `internal.unknown` code.
    pub fn internal(message: impl Into<String>) -> Self {
        Self::new(CoreErrorCode::InternalUnknown, message)
    }
}

impl fmt::Display for CoreError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}: {}", self.code, self.message)
    }
}

impl std::error::Error for CoreError {}

#[cfg(test)]
mod tests {
    use super::*;

    /// Exhaustive on purpose: adding a variant fails to compile here until it
    /// is given an index. The test below then also requires `ALL` to contain it.
    const fn ordinal(code: CoreErrorCode) -> usize {
        match code {
            CoreErrorCode::LockHeldByOther => 0,
            CoreErrorCode::LockUnavailable => 1,
            CoreErrorCode::PathAppDataUnavailable => 2,
            CoreErrorCode::OperationCancelled => 3,
            CoreErrorCode::InternalUnknown => 4,
            CoreErrorCode::CoreNotStarted => 5,
            CoreErrorCode::RegistryOpenFailed => 6,
            CoreErrorCode::RegistryReadFailed => 7,
            CoreErrorCode::ServerRunning => 8,
            CoreErrorCode::ServerOperationFailed => 9,
            CoreErrorCode::ConfigWriteFailed => 10,
            CoreErrorCode::ServerInvalidName => 11,
            CoreErrorCode::ServerInvalidPort => 12,
            CoreErrorCode::ServerInvalidMemory => 13,
            CoreErrorCode::ServerInvalidRequest => 14,
            CoreErrorCode::DownloadNetworkFailed => 15,
            CoreErrorCode::DownloadChecksumMismatch => 16,
            CoreErrorCode::DownloadTooLarge => 17,
            CoreErrorCode::DownloadUnavailable => 18,
            CoreErrorCode::ImportTooLarge => 19,
            CoreErrorCode::ImportInvalidFolder => 20,
            CoreErrorCode::ImportTimedOut => 21,
            CoreErrorCode::ImportSessionExpired => 22,
            CoreErrorCode::ServerEulaRequired => 23,
            CoreErrorCode::ServerJavaInvalid => 24,
            CoreErrorCode::ServerLimitReached => 25,
            CoreErrorCode::ServerNotRunning => 26,
            CoreErrorCode::ServerCommandRejected => 27,
            CoreErrorCode::FilesAlreadyExists => 28,
            CoreErrorCode::FilesTooLarge => 29,
            CoreErrorCode::FilesNotText => 30,
            CoreErrorCode::FilesInvalidName => 31,
            CoreErrorCode::ServerNotFound => 32,
            CoreErrorCode::ServerUnmanaged => 33,
            CoreErrorCode::PropertiesMissing => 34,
            CoreErrorCode::PropertiesMalformed => 35,
            CoreErrorCode::PropertiesInvalid => 36,
            CoreErrorCode::PropertiesIo => 37,
            CoreErrorCode::PlayerInvalidName => 38,
            CoreErrorCode::PlayerInvalidIp => 39,
            CoreErrorCode::PlayerInvalidFile => 40,
            CoreErrorCode::PlayerListTooLarge => 41,
            CoreErrorCode::PlayerMalformedList => 42,
            CoreErrorCode::PlayerIo => 43,
            CoreErrorCode::ServerSettingsNotFound => 44,
            CoreErrorCode::ServerSettingsUnmanaged => 45,
            CoreErrorCode::ServerSettingsInvalidName => 46,
            CoreErrorCode::ServerSettingsInvalidPort => 47,
            CoreErrorCode::ServerSettingsInvalidMemory => 48,
            CoreErrorCode::ServerSettingsInvalidRequest => 49,
            CoreErrorCode::ServerSettingsIo => 50,
            CoreErrorCode::ServerSettingsRegistry => 51,
            CoreErrorCode::BackupInvalidName => 52,
            CoreErrorCode::BackupNotFound => 53,
            CoreErrorCode::BackupCorruptArchive => 54,
            CoreErrorCode::BackupCatalogFailed => 55,
            CoreErrorCode::BackupRestoreFailed => 56,
            CoreErrorCode::BackupInvalidSource => 57,
            CoreErrorCode::BackupIo => 58,
            CoreErrorCode::PluginCatalogFailed => 59,
            CoreErrorCode::PluginInvalidRequest => 60,
            CoreErrorCode::PluginInstallFailed => 61,
            CoreErrorCode::PluginSessionExpired => 62,
            CoreErrorCode::PluginIo => 63,
            CoreErrorCode::PluginIncompatible => 64,
            CoreErrorCode::PluginUnverifiedBlocked => 65,
            CoreErrorCode::PluginSourceRejected => 66,
            CoreErrorCode::PluginDestinationRejected => 67,
            CoreErrorCode::JavaInvalidRequest => 68,
            CoreErrorCode::JavaInUse => 69,
            CoreErrorCode::JavaDuplicate => 70,
            CoreErrorCode::JavaUnsupportedPlatform => 71,
            CoreErrorCode::JavaInvalidExecutable => 72,
            CoreErrorCode::JavaProbeFailed => 73,
            CoreErrorCode::JavaArchiveInvalid => 74,
            CoreErrorCode::JavaRegistryInvalid => 75,
            CoreErrorCode::JavaInstallFailed => 76,
            CoreErrorCode::ServerJarUnsupported => 77,
            CoreErrorCode::ServerJarNotAvailable => 78,
            CoreErrorCode::ServerJarUnverified => 79,
            CoreErrorCode::ServerJarPlanExpired => 80,
            CoreErrorCode::ServerJarProfileChanged => 81,
            CoreErrorCode::ServerJarInstallFailed => 82,
            CoreErrorCode::ServerJarInvalidRequest => 83,
            CoreErrorCode::ServerVersionLocked => 84,
            CoreErrorCode::ProxyInvalidRequest => 85,
            CoreErrorCode::ProxyInvalidPort => 86,
            CoreErrorCode::ProxyPortExhausted => 87,
            CoreErrorCode::ProxyBackendIsProxy => 88,
            CoreErrorCode::NgrokInvalidRequest => 89,
            CoreErrorCode::NgrokTokenMissing => 90,
            CoreErrorCode::NgrokTokenInvalid => 91,
            CoreErrorCode::NgrokTokenAccessDenied => 92,
            CoreErrorCode::NgrokTokenStoreFailed => 93,
            CoreErrorCode::NgrokNotInstalled => 94,
            CoreErrorCode::NgrokBinaryInvalid => 95,
            CoreErrorCode::NgrokNotRunning => 96,
            CoreErrorCode::NgrokStartFailed => 97,
            CoreErrorCode::NgrokStopFailed => 98,
            CoreErrorCode::NgrokShuttingDown => 99,
            CoreErrorCode::NgrokDownloadRejected => 100,
            CoreErrorCode::NgrokArchiveInvalid => 101,
            CoreErrorCode::NgrokInstallFailed => 102,
            CoreErrorCode::PluginVersionNotFound => 103,
        }
    }

    const VARIANT_COUNT: usize = 104;

    /// Checks `^[a-z]+(_[a-z]+)*\.[a-z]+(_[a-z]+)*$` without a regex crate.
    fn is_valid_code_string(s: &str) -> bool {
        let Some((domain, reason)) = s.split_once('.') else {
            return false;
        };
        is_snake_segment(domain) && is_snake_segment(reason)
    }

    /// Matches `[a-z]+(_[a-z]+)*`: non-empty lowercase words joined by single underscores.
    fn is_snake_segment(s: &str) -> bool {
        s.split('_')
            .all(|word| !word.is_empty() && word.chars().all(|c| c.is_ascii_lowercase()))
    }

    #[test]
    fn code_strings_match_naming_rule() {
        for code in CoreErrorCode::ALL {
            let s = code.as_str();
            assert!(is_valid_code_string(s), "invalid code string: {s}");
        }
        assert!(!is_valid_code_string("lock"));
        assert!(!is_valid_code_string("Lock.held"));
        assert!(!is_valid_code_string("lock..held"));
        assert!(!is_valid_code_string("lock.held_"));
        assert!(!is_valid_code_string("lock.held.more"));
    }

    #[test]
    fn code_strings_and_retry_defaults_match_contract() {
        let expected = [
            (CoreErrorCode::LockHeldByOther, "lock.held_by_other", true),
            (CoreErrorCode::LockUnavailable, "lock.unavailable", false),
            (
                CoreErrorCode::PathAppDataUnavailable,
                "path.app_data_unavailable",
                false,
            ),
            (
                CoreErrorCode::OperationCancelled,
                "operation.cancelled",
                false,
            ),
            (CoreErrorCode::InternalUnknown, "internal.unknown", false),
            (CoreErrorCode::CoreNotStarted, "core.not_started", true),
            (
                CoreErrorCode::RegistryOpenFailed,
                "registry.open_failed",
                false,
            ),
            (
                CoreErrorCode::RegistryReadFailed,
                "registry.read_failed",
                true,
            ),
            (CoreErrorCode::ServerRunning, "server.running", true),
            (
                CoreErrorCode::ServerOperationFailed,
                "server.operation_failed",
                false,
            ),
            (
                CoreErrorCode::ConfigWriteFailed,
                "config.write_failed",
                true,
            ),
            (
                CoreErrorCode::ServerInvalidName,
                "server.invalid_name",
                false,
            ),
            (
                CoreErrorCode::ServerInvalidPort,
                "server.invalid_port",
                false,
            ),
            (
                CoreErrorCode::ServerInvalidMemory,
                "server.invalid_memory",
                false,
            ),
            (
                CoreErrorCode::ServerInvalidRequest,
                "server.invalid_request",
                false,
            ),
            (
                CoreErrorCode::DownloadNetworkFailed,
                "download.network_failed",
                true,
            ),
            (
                CoreErrorCode::DownloadChecksumMismatch,
                "download.checksum_mismatch",
                true,
            ),
            (CoreErrorCode::DownloadTooLarge, "download.too_large", false),
            (
                CoreErrorCode::DownloadUnavailable,
                "download.unavailable",
                true,
            ),
            (CoreErrorCode::ImportTooLarge, "import.too_large", false),
            (
                CoreErrorCode::ImportInvalidFolder,
                "import.invalid_folder",
                false,
            ),
            (CoreErrorCode::ImportTimedOut, "import.timed_out", true),
            (
                CoreErrorCode::ImportSessionExpired,
                "import.session_expired",
                true,
            ),
            (
                CoreErrorCode::ServerEulaRequired,
                "server.eula_required",
                true,
            ),
            (
                CoreErrorCode::ServerJavaInvalid,
                "server.java_invalid",
                false,
            ),
            (
                CoreErrorCode::ServerLimitReached,
                "server.limit_reached",
                true,
            ),
            (CoreErrorCode::ServerNotRunning, "server.not_running", false),
            (
                CoreErrorCode::ServerCommandRejected,
                "server.command_rejected",
                true,
            ),
            (
                CoreErrorCode::FilesAlreadyExists,
                "files.already_exists",
                false,
            ),
            (CoreErrorCode::FilesTooLarge, "files.too_large", false),
            (CoreErrorCode::FilesNotText, "files.not_text", false),
            (CoreErrorCode::FilesInvalidName, "files.invalid_name", false),
            (CoreErrorCode::ServerNotFound, "server.not_found", false),
            (CoreErrorCode::ServerUnmanaged, "server.unmanaged", false),
            (
                CoreErrorCode::PropertiesMissing,
                "properties.missing",
                false,
            ),
            (
                CoreErrorCode::PropertiesMalformed,
                "properties.malformed",
                false,
            ),
            (
                CoreErrorCode::PropertiesInvalid,
                "properties.invalid",
                false,
            ),
            (CoreErrorCode::PropertiesIo, "properties.io", true),
            (
                CoreErrorCode::PlayerInvalidName,
                "player.invalid_name",
                false,
            ),
            (CoreErrorCode::PlayerInvalidIp, "player.invalid_ip", false),
            (
                CoreErrorCode::PlayerInvalidFile,
                "player.invalid_file",
                false,
            ),
            (
                CoreErrorCode::PlayerListTooLarge,
                "player.list_too_large",
                false,
            ),
            (
                CoreErrorCode::PlayerMalformedList,
                "player.malformed_list",
                false,
            ),
            (CoreErrorCode::PlayerIo, "player.io", true),
            (
                CoreErrorCode::ServerSettingsNotFound,
                "server_settings.not_found",
                false,
            ),
            (
                CoreErrorCode::ServerSettingsUnmanaged,
                "server_settings.unmanaged",
                false,
            ),
            (
                CoreErrorCode::ServerSettingsInvalidName,
                "server_settings.invalid_name",
                false,
            ),
            (
                CoreErrorCode::ServerSettingsInvalidPort,
                "server_settings.invalid_port",
                false,
            ),
            (
                CoreErrorCode::ServerSettingsInvalidMemory,
                "server_settings.invalid_memory",
                false,
            ),
            (
                CoreErrorCode::ServerSettingsInvalidRequest,
                "server_settings.invalid_request",
                false,
            ),
            (CoreErrorCode::ServerSettingsIo, "server_settings.io", true),
            (
                CoreErrorCode::ServerSettingsRegistry,
                "server_settings.registry",
                true,
            ),
            (
                CoreErrorCode::BackupInvalidName,
                "backup.invalid_name",
                false,
            ),
            (CoreErrorCode::BackupNotFound, "backup.not_found", false),
            (
                CoreErrorCode::BackupCorruptArchive,
                "backup.corrupt_archive",
                false,
            ),
            (
                CoreErrorCode::BackupCatalogFailed,
                "backup.catalog_failed",
                true,
            ),
            (
                CoreErrorCode::BackupRestoreFailed,
                "backup.restore_failed",
                false,
            ),
            (
                CoreErrorCode::BackupInvalidSource,
                "backup.invalid_source",
                false,
            ),
            (CoreErrorCode::BackupIo, "backup.io", true),
            (CoreErrorCode::JavaInUse, "java.in_use", true),
            (CoreErrorCode::JavaDuplicate, "java.duplicate", false),
            (
                CoreErrorCode::JavaInstallFailed,
                "java.install_failed",
                true,
            ),
            (
                CoreErrorCode::ServerJarUnverified,
                "server_jar.unverified",
                false,
            ),
            (
                CoreErrorCode::ServerJarPlanExpired,
                "server_jar.plan_expired",
                true,
            ),
            (
                CoreErrorCode::ServerVersionLocked,
                "server.version_locked",
                false,
            ),
            (
                CoreErrorCode::ProxyInvalidRequest,
                "proxy.invalid_request",
                false,
            ),
            (CoreErrorCode::ProxyInvalidPort, "proxy.invalid_port", false),
            (
                CoreErrorCode::ProxyPortExhausted,
                "proxy.port_exhausted",
                false,
            ),
            (
                CoreErrorCode::ProxyBackendIsProxy,
                "proxy.backend_is_proxy",
                false,
            ),
            (
                CoreErrorCode::NgrokInvalidRequest,
                "ngrok.invalid_request",
                false,
            ),
            (
                CoreErrorCode::NgrokTokenMissing,
                "ngrok.token_missing",
                false,
            ),
            (
                CoreErrorCode::NgrokTokenInvalid,
                "ngrok.token_invalid",
                false,
            ),
            (
                CoreErrorCode::NgrokTokenAccessDenied,
                "ngrok.token_access_denied",
                true,
            ),
            (
                CoreErrorCode::NgrokTokenStoreFailed,
                "ngrok.token_store_failed",
                true,
            ),
            (
                CoreErrorCode::NgrokNotInstalled,
                "ngrok.not_installed",
                false,
            ),
            (
                CoreErrorCode::NgrokBinaryInvalid,
                "ngrok.binary_invalid",
                false,
            ),
            (CoreErrorCode::NgrokNotRunning, "ngrok.not_running", false),
            (CoreErrorCode::NgrokStartFailed, "ngrok.start_failed", true),
            (CoreErrorCode::NgrokStopFailed, "ngrok.stop_failed", true),
            (
                CoreErrorCode::NgrokShuttingDown,
                "ngrok.shutting_down",
                false,
            ),
            (
                CoreErrorCode::NgrokDownloadRejected,
                "ngrok.download_rejected",
                false,
            ),
            (
                CoreErrorCode::NgrokArchiveInvalid,
                "ngrok.archive_invalid",
                false,
            ),
            (
                CoreErrorCode::NgrokInstallFailed,
                "ngrok.install_failed",
                true,
            ),
            (
                CoreErrorCode::PluginVersionNotFound,
                "plugin.version_not_found",
                false,
            ),
        ];
        for (code, wire, retryable) in expected {
            assert_eq!(code.as_str(), wire);
            assert_eq!(code.default_retryable(), retryable, "{wire}");
        }
    }

    #[test]
    fn all_lists_every_variant_exactly_once() {
        assert_eq!(CoreErrorCode::ALL.len(), VARIANT_COUNT);

        let mut seen = [0usize; VARIANT_COUNT];
        for code in CoreErrorCode::ALL {
            seen[ordinal(*code)] += 1;
        }
        assert!(seen.iter().all(|&count| count == 1), "counts: {seen:?}");
    }

    #[test]
    fn parse_is_inverse_of_as_str() {
        for code in CoreErrorCode::ALL {
            assert_eq!(CoreErrorCode::parse(code.as_str()), Some(*code));
        }
        assert_eq!(CoreErrorCode::parse("lock.unknown"), None);
        assert_eq!(CoreErrorCode::parse(""), None);
    }

    #[test]
    fn new_uses_default_retryable() {
        for code in CoreErrorCode::ALL {
            let error = CoreError::new(*code, "message");
            assert_eq!(error.code, *code);
            assert_eq!(error.retryable, code.default_retryable());
        }
    }

    #[test]
    fn with_retryable_overrides_default() {
        let error = CoreError::new(CoreErrorCode::LockHeldByOther, "held").with_retryable(false);
        assert!(!error.retryable);
        assert_eq!(error.code, CoreErrorCode::LockHeldByOther);

        let error = CoreError::new(CoreErrorCode::InternalUnknown, "boom").with_retryable(true);
        assert!(error.retryable);
    }

    #[test]
    fn cancelled_has_operation_cancelled_code() {
        let error = CoreError::cancelled();
        assert_eq!(error.code, CoreErrorCode::OperationCancelled);
        assert_eq!(error.message, "Operation cancelled.");
        assert!(!error.retryable);
    }

    #[test]
    fn internal_has_internal_unknown_code() {
        let error = CoreError::internal("unexpected state");
        assert_eq!(error.code, CoreErrorCode::InternalUnknown);
        assert_eq!(error.message, "unexpected state");
        assert!(!error.retryable);
    }

    #[test]
    fn display_formats_code_and_message() {
        let error = CoreError::new(
            CoreErrorCode::LockHeldByOther,
            "Another instance is running.",
        );
        assert_eq!(
            error.to_string(),
            "lock.held_by_other: Another instance is running."
        );
        assert_eq!(
            CoreErrorCode::InternalUnknown.to_string(),
            "internal.unknown"
        );
    }

    #[test]
    fn localization_key_prefixes_error() {
        assert_eq!(
            CoreErrorCode::LockHeldByOther.localization_key(),
            "error.lock.held_by_other"
        );
        for code in CoreErrorCode::ALL {
            assert_eq!(code.localization_key(), format!("error.{}", code.as_str()));
        }
    }

    #[test]
    fn core_error_implements_std_error() {
        fn assert_error<E: std::error::Error>(_: &E) {}
        assert_error(&CoreError::cancelled());
    }
}
