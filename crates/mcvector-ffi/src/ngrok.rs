//! The ngrok tunnel for the Native edition (OP-NGROK-001..007, EVT-007).
//!
//! The tunnel is process-wide, like the running servers. Its auth token lives in
//! the OS credential store under this build's identifier:
//! `com.tukuyomi032.mcvector` in release builds and `com.tukuyomi032.mcvector.debug`
//! in debug builds, the same split the data folders use. The token only crosses
//! this boundary when the user saves it; no call returns it.
use super::java_runtimes::redacted_error;
use super::*;
use mcvector_core::ngrok::{self as core_ngrok, NgrokContext, NgrokRuntime};
use mcvector_core::secret_store::{OsSecretStore, SecretStore, TokenStatus};

/// The one tunnel of this process. Its events are forwarded to the observer
/// set with [`subscribe_ngrok_events`].
static TUNNEL: LazyLock<NgrokRuntime> = LazyLock::new(|| {
    let runtime = NgrokRuntime::new();
    let forwarder: Arc<dyn core_ngrok::NgrokObserver> = Arc::new(NgrokForwarder);
    runtime.set_observer(Some(forwarder));
    runtime
});

static NGROK_OBSERVER: RwLock<Option<Arc<dyn NgrokEventObserver>>> = RwLock::new(None);

/// Whether the ngrok auth token is saved (OP-NGROK-003). A store that refuses
/// access is `AccessDenied`, never `Missing`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum NgrokTokenStatus {
    Missing,
    Present,
    AccessDenied,
}

impl From<TokenStatus> for NgrokTokenStatus {
    fn from(status: TokenStatus) -> Self {
        match status {
            TokenStatus::Missing => Self::Missing,
            TokenStatus::Present => Self::Present,
            TokenStatus::AccessDenied => Self::AccessDenied,
        }
    }
}

/// Where the tunnel is in its life cycle.
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum NgrokStatus {
    Stopped,
    /// The binary is downloading before the first start; `progress` is 0...100.
    Downloading {
        progress: u32,
    },
    Connecting,
    Connected,
    /// ngrok reported an error while its process keeps running.
    Error {
        message: String,
    },
    /// A stop was asked for and has not been confirmed. Never shown as stopped.
    Stopping,
}

impl From<core_ngrok::NgrokStatus> for NgrokStatus {
    fn from(status: core_ngrok::NgrokStatus) -> Self {
        match status {
            core_ngrok::NgrokStatus::Stopped => Self::Stopped,
            core_ngrok::NgrokStatus::Downloading { progress } => Self::Downloading { progress },
            core_ngrok::NgrokStatus::Connecting => Self::Connecting,
            core_ngrok::NgrokStatus::Connected => Self::Connected,
            core_ngrok::NgrokStatus::Error { message } => Self::Error { message },
            core_ngrok::NgrokStatus::Stopping => Self::Stopping,
        }
    }
}

/// What the tunnel looks like right now (OP-NGROK-006).
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Record)]
pub struct NgrokSnapshot {
    pub status: NgrokStatus,
    /// The public address, such as `tcp://0.tcp.ngrok.io:12345`, when connected.
    pub url: Option<String>,
    /// The server the tunnel forwards to, while one is starting, running or stopping.
    pub server_id: Option<String>,
    /// The last 200 log lines, oldest first, token redacted.
    pub recent_log: Vec<String>,
}

impl From<core_ngrok::NgrokSnapshot> for NgrokSnapshot {
    fn from(snapshot: core_ngrok::NgrokSnapshot) -> Self {
        Self {
            status: snapshot.status.into(),
            url: snapshot.url,
            server_id: snapshot.server_id,
            recent_log: snapshot.recent_log,
        }
    }
}

/// EVT-007 `NgrokStatus` payload. `server_id` is absent for changes that
/// belong to no server.
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Record)]
pub struct NgrokStatusEvent {
    pub status: NgrokStatus,
    pub url: Option<String>,
    pub server_id: Option<String>,
}

impl From<core_ngrok::NgrokStatusEvent> for NgrokStatusEvent {
    fn from(event: core_ngrok::NgrokStatusEvent) -> Self {
        Self {
            status: event.status.into(),
            url: event.url,
            server_id: event.server_id,
        }
    }
}

/// EVT-007 `NgrokLog` payload: one redacted line of ngrok output.
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Record)]
pub struct NgrokLogEvent {
    pub line: String,
    pub server_id: Option<String>,
}

impl From<core_ngrok::NgrokLogEvent> for NgrokLogEvent {
    fn from(event: core_ngrok::NgrokLogEvent) -> Self {
        Self {
            line: event.line,
            server_id: event.server_id,
        }
    }
}

/// Receives tunnel status changes and log lines. Called from background threads.
#[uniffi::export(with_foreign)]
pub trait NgrokEventObserver: Send + Sync {
    fn on_status(&self, event: NgrokStatusEvent);
    fn on_log(&self, event: NgrokLogEvent);
}

/// Forwards core events to the observer set with [`subscribe_ngrok_events`].
struct NgrokForwarder;

impl core_ngrok::NgrokObserver for NgrokForwarder {
    fn on_status(&self, event: core_ngrok::NgrokStatusEvent) {
        if let Some(observer) = ngrok_observer() {
            observer.on_status(event.into());
        }
    }

    fn on_log(&self, event: core_ngrok::NgrokLogEvent) {
        if let Some(observer) = ngrok_observer() {
            observer.on_log(event.into());
        }
    }
}

fn ngrok_observer() -> Option<Arc<dyn NgrokEventObserver>> {
    NGROK_OBSERVER
        .read()
        .ok()
        .and_then(|current| current.clone())
}

/// The bundle identifier the credential item is filed under. Release builds
/// share the Tauri edition's item; debug builds get their own.
fn ngrok_identifier() -> &'static str {
    if cfg!(debug_assertions) {
        paths::DEBUG_DATA_IDENTIFIER
    } else {
        paths::SHARED_DATA_IDENTIFIER
    }
}

fn ngrok_secrets() -> Arc<dyn SecretStore> {
    Arc::new(OsSecretStore::new(ngrok_identifier()))
}

fn ngrok_context(data_dir: PathBuf) -> NgrokContext {
    NgrokContext {
        data_dir,
        secrets: ngrok_secrets(),
    }
}

/// Sets the one observer of tunnel events (replacing any earlier one).
#[uniffi::export]
pub fn subscribe_ngrok_events(observer: Arc<dyn NgrokEventObserver>) {
    if let Ok(mut current) = NGROK_OBSERVER.write() {
        *current = Some(observer);
    }
}

/// Whether an ngrok auth token is saved. Never returns the token itself.
#[uniffi::export]
pub fn ngrok_token_status() -> Result<NgrokTokenStatus, FfiError> {
    core_ngrok::token::status(ngrok_secrets().as_ref())
        .map(Into::into)
        .map_err(FfiError::from)
}

/// Saves the ngrok auth token after trimming it. A failed write keeps the
/// previous token.
#[uniffi::export]
pub fn set_ngrok_token(token: String) -> Result<(), FfiError> {
    core_ngrok::token::set(ngrok_secrets().as_ref(), &token).map_err(FfiError::from)
}

/// Deletes the saved ngrok auth token.
#[uniffi::export]
pub fn clear_ngrok_token() -> Result<(), FfiError> {
    core_ngrok::token::clear(ngrok_secrets().as_ref()).map_err(FfiError::from)
}

/// The tunnel as it is now. Screens call this when they open, so a running
/// tunnel still shows as on after they were closed.
#[uniffi::export]
pub fn ngrok_snapshot() -> NgrokSnapshot {
    TUNNEL.snapshot().into()
}

/// Starts a tunnel to `port` for `server_id`, downloading ngrok first when it is
/// missing, and replacing a running tunnel. Only `tcp` is supported. Progress
/// arrives as `Downloading` status events.
#[uniffi::export(async_runtime = "tokio")]
pub async fn start_ngrok(protocol: String, port: u16, server_id: String) -> Result<(), FfiError> {
    let (data, _, _) = session_handles()?;
    let context = ngrok_context(data.clone());
    TUNNEL
        .ensure_and_start(&context, &protocol, port, &server_id)
        .await
        .map_err(|error| ngrok_error(error, &data))
}

/// Stops the tunnel. Fails with `ngrok.not_running` when none is running.
#[uniffi::export(async_runtime = "tokio")]
pub async fn stop_ngrok() -> Result<(), FfiError> {
    TUNNEL.stop().await.map_err(FfiError::from)
}

/// Stops the tunnel for app shutdown and refuses later starts. Called from
/// [`shutdown_all_servers`].
pub(crate) async fn shutdown_tunnel() -> Result<(), FfiError> {
    TUNNEL.shutdown().await.map_err(FfiError::from)
}

fn ngrok_error(error: CoreError, data: &Path) -> FfiError {
    redacted_error(error, data)
}

#[cfg(test)]
mod tests {
    use super::test_support::{assert_error_code, lock, reset, runtime, CoreSession};
    use super::*;

    #[test]
    fn token_status_maps_every_core_variant_and_keeps_denied_apart_from_missing() {
        assert_eq!(
            NgrokTokenStatus::from(TokenStatus::Missing),
            NgrokTokenStatus::Missing
        );
        assert_eq!(
            NgrokTokenStatus::from(TokenStatus::Present),
            NgrokTokenStatus::Present
        );
        assert_eq!(
            NgrokTokenStatus::from(TokenStatus::AccessDenied),
            NgrokTokenStatus::AccessDenied
        );
    }

    #[test]
    fn status_variants_keep_their_payloads_across_the_boundary() {
        let cases = [
            (core_ngrok::NgrokStatus::Stopped, NgrokStatus::Stopped),
            (
                core_ngrok::NgrokStatus::Downloading { progress: 42 },
                NgrokStatus::Downloading { progress: 42 },
            ),
            (core_ngrok::NgrokStatus::Connecting, NgrokStatus::Connecting),
            (core_ngrok::NgrokStatus::Connected, NgrokStatus::Connected),
            (
                core_ngrok::NgrokStatus::Error {
                    message: "authentication failed".into(),
                },
                NgrokStatus::Error {
                    message: "authentication failed".into(),
                },
            ),
            (core_ngrok::NgrokStatus::Stopping, NgrokStatus::Stopping),
        ];
        for (core, expected) in cases {
            assert_eq!(NgrokStatus::from(core), expected);
        }
    }

    #[test]
    fn events_and_snapshots_keep_the_server_and_the_log() {
        let event = NgrokStatusEvent::from(core_ngrok::NgrokStatusEvent {
            status: core_ngrok::NgrokStatus::Stopped,
            url: None,
            server_id: Some("server-1".into()),
        });
        assert_eq!(event.server_id.as_deref(), Some("server-1"));
        assert_eq!(event.status, NgrokStatus::Stopped);

        let log = NgrokLogEvent::from(core_ngrok::NgrokLogEvent {
            line: "lvl=info msg=started".into(),
            server_id: None,
        });
        assert_eq!(log.server_id, None);

        let snapshot = NgrokSnapshot::from(core_ngrok::NgrokSnapshot {
            status: core_ngrok::NgrokStatus::Connected,
            url: Some("tcp://0.tcp.ngrok.io:12345".into()),
            server_id: Some("server-1".into()),
            recent_log: vec!["line".into()],
        });
        assert_eq!(snapshot.status, NgrokStatus::Connected);
        assert_eq!(snapshot.url.as_deref(), Some("tcp://0.tcp.ngrok.io:12345"));
        assert_eq!(snapshot.recent_log, ["line"]);
    }

    #[test]
    fn the_credential_identifier_follows_the_build_like_the_data_folders() {
        let expected = if cfg!(debug_assertions) {
            "com.tukuyomi032.mcvector.debug"
        } else {
            "com.tukuyomi032.mcvector"
        };
        assert_eq!(ngrok_identifier(), expected);
    }

    #[test]
    fn error_mapping_keeps_the_stable_code_and_redacts_the_data_folder() {
        let data = Path::new("/private/ffi-ngrok-data");
        let error = ngrok_error(
            CoreError::new(
                CoreErrorCode::NgrokInstallFailed,
                "failed inside /private/ffi-ngrok-data/ngrok",
            ),
            data,
        );
        match error {
            FfiError::Core {
                code,
                message,
                retryable,
            } => {
                assert_eq!(code, "ngrok.install_failed");
                assert_eq!(message, "failed inside <data>/ngrok");
                assert!(retryable);
            }
        }
    }

    #[test]
    fn start_validates_the_request_before_it_does_anything() {
        let _session = CoreSession::start();
        let runtime = runtime();
        assert_error_code(
            runtime.block_on(start_ngrok("udp".into(), 12345, "server-1".into())),
            CoreErrorCode::NgrokInvalidRequest,
        );
        assert_error_code(
            runtime.block_on(start_ngrok("tcp".into(), 0, "server-1".into())),
            CoreErrorCode::NgrokInvalidRequest,
        );
        assert_error_code(
            runtime.block_on(start_ngrok("tcp".into(), 12345, " ".into())),
            CoreErrorCode::NgrokInvalidRequest,
        );
    }

    #[test]
    fn start_needs_the_core_session_and_stop_needs_a_running_tunnel() {
        let _guard = lock();
        reset();
        let runtime = runtime();
        assert_error_code(
            runtime.block_on(start_ngrok("tcp".into(), 12345, "server-1".into())),
            CoreErrorCode::CoreNotStarted,
        );
        assert_error_code(
            runtime.block_on(stop_ngrok()),
            CoreErrorCode::NgrokNotRunning,
        );
    }
}
