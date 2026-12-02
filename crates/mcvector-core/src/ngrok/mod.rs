//! The ngrok TCP tunnel shared by the Tauri and native editions (ADR-004,
//! OP-NGROK-001..007, EVT-007).
//!
//! [`NgrokRuntime`] owns the one tunnel of this process: the child process, its
//! status, the tunnel URL and the last [`LOG_LINE_LIMIT`] log lines. Every
//! change is pushed to the [`NgrokObserver`]. The auth token is read from the
//! credential store only when a tunnel starts. It is passed to the child in
//! its environment and redacted from everything else.

mod download;
mod process;
pub mod token;

use std::collections::VecDeque;
use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError, RwLock};
use std::time::Duration;

use tokio::io::{AsyncBufReadExt, BufReader};
use tokio::process::{Child, ChildStderr, ChildStdout, Command};
use tokio::sync::{mpsc, watch, Mutex as AsyncMutex};

use crate::error::{CoreError, CoreErrorCode};
use crate::managed_path::is_link_or_reparse_point;
use crate::operations::{GlobalOperation, OperationKind, ServerOperationManager};
use crate::secret_store::SecretStore;

/// Log lines kept for [`NgrokSnapshot::recent_log`].
pub const LOG_LINE_LIMIT: usize = 200;
/// The only tunnel protocol the runtime starts.
pub const TUNNEL_PROTOCOL: &str = "tcp";
/// How long a stop may take before it is reported as failed.
const STOP_TIMEOUT: Duration = Duration::from_secs(6);
const MANAGED_DIR_NAME: &str = "ngrok";

/// Where the tunnel is in its life cycle.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum NgrokStatus {
    Stopped,
    /// The binary is being downloaded; `progress` is a whole percentage, 0...100.
    Downloading {
        progress: u32,
    },
    Connecting,
    Connected,
    /// ngrok reported an error while its process keeps running. `message` has no secrets.
    Error {
        message: String,
    },
    /// A stop was requested and has not been confirmed. Never shown as stopped.
    Stopping,
}

impl NgrokStatus {
    /// The lowercase name the Tauri edition sends to the renderer.
    pub fn wire_name(&self) -> &'static str {
        match self {
            Self::Stopped => "stopped",
            Self::Downloading { .. } => "downloading",
            Self::Connecting => "connecting",
            Self::Connected => "connected",
            Self::Error { .. } => "error",
            Self::Stopping => "stopping",
        }
    }
}

/// What the tunnel looks like right now.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct NgrokSnapshot {
    pub status: NgrokStatus,
    /// The public address, such as `tcp://0.tcp.ngrok.io:12345`, when connected.
    pub url: Option<String>,
    /// The server the tunnel forwards to, while one is starting, running or stopping.
    pub server_id: Option<String>,
    /// The last [`LOG_LINE_LIMIT`] log lines, oldest first, token redacted.
    pub recent_log: Vec<String>,
}

/// EVT-007 `NgrokStatus` payload: a status change of the shared tunnel.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct NgrokStatusEvent {
    pub status: NgrokStatus,
    pub url: Option<String>,
    /// Omitted when the change does not belong to a server.
    pub server_id: Option<String>,
}

/// EVT-007 `NgrokLog` payload: one redacted line of ngrok output.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct NgrokLogEvent {
    pub line: String,
    pub server_id: Option<String>,
}

/// Receives tunnel changes. Called from background tasks, so it must not block.
pub trait NgrokObserver: Send + Sync {
    fn on_status(&self, event: NgrokStatusEvent);
    fn on_log(&self, event: NgrokLogEvent);
}

/// What every runtime call needs from its caller.
#[derive(Clone)]
pub struct NgrokContext {
    /// The app data root. The binary lives in `<data_dir>/ngrok`.
    pub data_dir: PathBuf,
    /// Where the auth token is kept.
    pub secrets: Arc<dyn SecretStore>,
}

/// The `ngrok` binary path under `data_dir`, checked the way the Tauri edition
/// always checked it: a real file, not a link, inside `<data_dir>/ngrok`,
/// named `ngrok`, and executable.
pub fn installed_binary(data_dir: &Path) -> Result<PathBuf, CoreError> {
    let allowed = managed_dir(data_dir);
    let binary = allowed.join(binary_file_name());
    validate_binary(&binary, &allowed)
}

/// Whether [`installed_binary`] accepts the managed binary.
pub fn is_installed(data_dir: &Path) -> bool {
    installed_binary(data_dir).is_ok()
}

/// The owner of the process's one ngrok tunnel. Cheap to clone; all clones share
/// the same tunnel.
#[derive(Clone)]
pub struct NgrokRuntime {
    shared: Arc<Shared>,
    /// Serializes start, stop and shutdown.
    lifecycle: Arc<AsyncMutex<()>>,
}

impl Default for NgrokRuntime {
    fn default() -> Self {
        Self::new()
    }
}

impl NgrokRuntime {
    /// A runtime with no observer and no tunnel running.
    pub fn new() -> Self {
        Self {
            shared: Arc::new(Shared {
                state: Mutex::new(State {
                    status: NgrokStatus::Stopped,
                    url: None,
                    server_id: None,
                    log: VecDeque::new(),
                    process: None,
                }),
                observer: RwLock::new(None),
                operations: ServerOperationManager::default(),
                generations: AtomicU64::new(0),
                shutting_down: AtomicBool::new(false),
            }),
            lifecycle: Arc::new(AsyncMutex::new(())),
        }
    }

    /// Sets the observer for status changes and log lines. `None` removes it.
    pub fn set_observer(&self, observer: Option<Arc<dyn NgrokObserver>>) {
        *self
            .shared
            .observer
            .write()
            .unwrap_or_else(PoisonError::into_inner) = observer;
    }

    /// The current status, URL, server and recent log lines.
    pub fn snapshot(&self) -> NgrokSnapshot {
        let state = self.shared.lock();
        NgrokSnapshot {
            status: state.status.clone(),
            url: state.url.clone(),
            server_id: state.server_id.clone(),
            recent_log: state.log.iter().cloned().collect(),
        }
    }

    /// Starts a tunnel to `port` for `server_id`, replacing a running one.
    /// Fails with [`CoreErrorCode::NgrokNotInstalled`] when the binary is missing.
    pub async fn start(
        &self,
        context: &NgrokContext,
        protocol: &str,
        port: u16,
        server_id: &str,
    ) -> Result<(), CoreError> {
        let request = TunnelRequest::new(protocol, port, server_id)?;
        let _lifecycle = self.lifecycle.lock().await;
        self.start_locked(context, &request).await
    }

    /// Downloads the binary when it is missing, then starts the tunnel. Download
    /// progress arrives as `Downloading` status events for `server_id`.
    pub async fn ensure_and_start(
        &self,
        context: &NgrokContext,
        protocol: &str,
        port: u16,
        server_id: &str,
    ) -> Result<(), CoreError> {
        self.ensure_and_start_from(
            context,
            protocol,
            port,
            server_id,
            &download::InstallSource::equinox(),
        )
        .await
    }

    /// Downloads the binary now, even when one is installed, and returns its path.
    pub async fn install(&self, context: &NgrokContext) -> Result<PathBuf, CoreError> {
        let path = self
            .run_install(context, &download::InstallSource::equinox(), false, None)
            .await?;
        self.end_pending_download();
        Ok(path)
    }

    /// Stops the running tunnel. Fails with [`CoreErrorCode::NgrokNotRunning`]
    /// when none is running. A stop that times out stays `Stopping`.
    pub async fn stop(&self) -> Result<(), CoreError> {
        let _lifecycle = self.lifecycle.lock().await;
        self.stop_child(true).await
    }

    /// Stops any tunnel and refuses every later start. Called when the app quits.
    /// Safe to call repeatedly.
    pub async fn shutdown(&self) -> Result<(), CoreError> {
        let _lifecycle = self.lifecycle.lock().await;
        self.shared.shutting_down.store(true, Ordering::SeqCst);
        self.stop_child(false).await
    }

    async fn ensure_and_start_from(
        &self,
        context: &NgrokContext,
        protocol: &str,
        port: u16,
        server_id: &str,
        source: &download::InstallSource,
    ) -> Result<(), CoreError> {
        let request = TunnelRequest::new(protocol, port, server_id)?;
        self.check_not_shutting_down()?;
        self.run_install(context, source, true, Some(&request.server_id))
            .await?;
        let started = {
            let _lifecycle = self.lifecycle.lock().await;
            self.start_locked(context, &request).await
        };
        if started.is_err() {
            self.end_pending_download();
        }
        started
    }

    /// Downloads the binary unless `only_if_missing` finds a valid one. Status
    /// shows `Downloading` while it runs. A failure ends the download state.
    async fn run_install(
        &self,
        context: &NgrokContext,
        source: &download::InstallSource,
        only_if_missing: bool,
        server_id: Option<&str>,
    ) -> Result<PathBuf, CoreError> {
        // One download at a time, shared with every other ngrok install.
        let _operation = self
            .shared
            .operations
            .acquire_global(
                GlobalOperation::NgrokRuntime,
                OperationKind::ArtifactInstall,
            )
            .await
            .map_err(|error| CoreError::new(CoreErrorCode::InternalUnknown, error))?;
        if only_if_missing {
            if let Ok(path) = installed_binary(&context.data_dir) {
                return Ok(path);
            }
        }

        let requested = server_id.map(str::to_owned);
        self.shared.publish_status(|state| {
            if state.process.is_some() {
                return false;
            }
            state.status = NgrokStatus::Downloading { progress: 0 };
            if let Some(id) = &requested {
                state.server_id = Some(id.clone());
            }
            true
        });

        let shared = self.shared.clone();
        let mut reported = 0_u32;
        let result = download::install_binary(&context.data_dir, source, move |progress| {
            if progress != reported {
                reported = progress;
                shared.publish_status(|state| {
                    if state.process.is_some()
                        || !matches!(state.status, NgrokStatus::Downloading { .. })
                    {
                        return false;
                    }
                    state.status = NgrokStatus::Downloading { progress };
                    true
                });
            }
        })
        .await;
        if result.is_err() {
            self.end_pending_download();
        }
        result
    }

    /// Leaves the download state when no tunnel is running. The status becomes
    /// stopped and the server is cleared, so the UI can match the event.
    fn end_pending_download(&self) {
        self.shared.publish_status(|state| {
            if state.process.is_some() || !matches!(state.status, NgrokStatus::Downloading { .. }) {
                return false;
            }
            state.status = NgrokStatus::Stopped;
            state.server_id = None;
            true
        });
    }

    fn check_not_shutting_down(&self) -> Result<(), CoreError> {
        if self.shared.shutting_down.load(Ordering::SeqCst) {
            return Err(CoreError::new(
                CoreErrorCode::NgrokShuttingDown,
                "MC-Vector is quitting, so the tunnel cannot start.",
            ));
        }
        Ok(())
    }

    /// The start sequence, run under the lifecycle lock: check the binary and the
    /// token, replace any running tunnel, then spawn.
    async fn start_locked(
        &self,
        context: &NgrokContext,
        request: &TunnelRequest,
    ) -> Result<(), CoreError> {
        self.check_not_shutting_down()?;
        let binary = installed_binary(&context.data_dir)?;
        let token = token::for_start(context.secrets.as_ref())?;
        self.stop_child(false).await?;
        self.spawn(&binary, &token, request)
    }

    fn spawn(&self, binary: &Path, token: &str, request: &TunnelRequest) -> Result<(), CoreError> {
        let mut child = Command::new(binary)
            .args([
                request.protocol.as_str(),
                &request.port.to_string(),
                "--log",
                "stdout",
            ])
            .env("NGROK_AUTHTOKEN", token)
            .kill_on_drop(true)
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .map_err(|error| {
                CoreError::new(
                    CoreErrorCode::NgrokStartFailed,
                    format!("Failed to start ngrok: {error}"),
                )
            })?;
        let stdout = child
            .stdout
            .take()
            .ok_or_else(|| start_failed("Failed to capture ngrok stdout"))?;
        let stderr = child
            .stderr
            .take()
            .ok_or_else(|| start_failed("Failed to capture ngrok stderr"))?;

        let generation = self.shared.generations.fetch_add(1, Ordering::SeqCst) + 1;
        let (control, control_rx) = mpsc::channel(2);
        let (exited_tx, exited_rx) = watch::channel(false);
        // Register the process before its monitors start, so a child that exits
        // at once cannot race the registration.
        let event = {
            let mut state = self.shared.lock();
            state.log.clear();
            state.url = None;
            state.server_id = Some(request.server_id.clone());
            state.status = NgrokStatus::Connecting;
            state.process = Some(ProcessHandle {
                generation,
                control,
                exited: exited_rx,
            });
            status_event(&state)
        };
        self.shared.emit_status(event);

        tokio::spawn(read_output(
            self.shared.clone(),
            generation,
            stdout,
            token.to_string(),
        ));
        tokio::spawn(drain(stderr));
        tokio::spawn(supervise_child(
            self.shared.clone(),
            generation,
            child,
            control_rx,
            exited_tx,
        ));
        Ok(())
    }

    /// Stops the registered process and waits until it is reaped. With
    /// `required` false, nothing running is not an error.
    async fn stop_child(&self, required: bool) -> Result<(), CoreError> {
        let process = { self.shared.lock().process.clone() };
        let Some(process) = process else {
            return if required {
                Err(CoreError::new(
                    CoreErrorCode::NgrokNotRunning,
                    "ngrok is not running.",
                ))
            } else {
                Ok(())
            };
        };

        self.shared.publish_for(process.generation, |state| {
            state.status = NgrokStatus::Stopping;
            true
        });
        // A kill already queued is enough; the bounded channel may be full.
        let _ = process.control.try_send(process::Control::Kill);
        match tokio::time::timeout(STOP_TIMEOUT, process::wait_for_exit(process.exited)).await {
            Ok(Ok(())) => Ok(()),
            _ => Err(CoreError::new(
                CoreErrorCode::NgrokStopFailed,
                "Timed out while stopping ngrok.",
            )),
        }
    }
}

fn start_failed(message: &str) -> CoreError {
    CoreError::new(CoreErrorCode::NgrokStartFailed, message)
}

fn invalid_request(message: &str) -> CoreError {
    CoreError::new(CoreErrorCode::NgrokInvalidRequest, message)
}

/// A start request after validation.
struct TunnelRequest {
    protocol: String,
    port: u16,
    server_id: String,
}

impl TunnelRequest {
    fn new(protocol: &str, port: u16, server_id: &str) -> Result<Self, CoreError> {
        let protocol = protocol.trim().to_ascii_lowercase();
        if protocol != TUNNEL_PROTOCOL {
            return Err(invalid_request("Unsupported ngrok protocol."));
        }
        if port == 0 {
            return Err(invalid_request(
                "The tunnel port must be between 1 and 65535.",
            ));
        }
        if server_id.trim().is_empty() {
            return Err(invalid_request("The tunnel needs a server."));
        }
        Ok(Self {
            protocol,
            port,
            server_id: server_id.to_string(),
        })
    }
}

/// The running child, as the runtime sees it.
#[derive(Clone)]
struct ProcessHandle {
    generation: u64,
    control: mpsc::Sender<process::Control>,
    exited: watch::Receiver<bool>,
}

struct State {
    status: NgrokStatus,
    url: Option<String>,
    server_id: Option<String>,
    log: VecDeque<String>,
    /// Set while a child runs. Monitors act only on the generation they own.
    process: Option<ProcessHandle>,
}

struct Shared {
    state: Mutex<State>,
    observer: RwLock<Option<Arc<dyn NgrokObserver>>>,
    operations: ServerOperationManager,
    generations: AtomicU64,
    shutting_down: AtomicBool,
}

fn is_current(state: &State, generation: u64) -> bool {
    state
        .process
        .as_ref()
        .is_some_and(|process| process.generation == generation)
}

fn status_event(state: &State) -> NgrokStatusEvent {
    NgrokStatusEvent {
        status: state.status.clone(),
        url: state.url.clone(),
        server_id: state.server_id.clone(),
    }
}

impl Shared {
    fn lock(&self) -> MutexGuard<'_, State> {
        self.state.lock().unwrap_or_else(PoisonError::into_inner)
    }

    fn current_observer(&self) -> Option<Arc<dyn NgrokObserver>> {
        self.observer
            .read()
            .unwrap_or_else(PoisonError::into_inner)
            .clone()
    }

    fn emit_status(&self, event: NgrokStatusEvent) {
        if let Some(observer) = self.current_observer() {
            observer.on_status(event);
        }
    }

    fn emit_log(&self, event: NgrokLogEvent) {
        if let Some(observer) = self.current_observer() {
            observer.on_log(event);
        }
    }

    /// Applies `change` and publishes the new status when it reports a change.
    fn publish_status(&self, change: impl FnOnce(&mut State) -> bool) {
        let event = {
            let mut state = self.lock();
            if !change(&mut state) {
                return;
            }
            status_event(&state)
        };
        self.emit_status(event);
    }

    /// Like [`Shared::publish_status`], but only while `generation` is the running child.
    fn publish_for(&self, generation: u64, change: impl FnOnce(&mut State) -> bool) {
        let event = {
            let mut state = self.lock();
            if !is_current(&state, generation) || !change(&mut state) {
                return;
            }
            status_event(&state)
        };
        self.emit_status(event);
    }

    /// Keeps the last [`LOG_LINE_LIMIT`] lines and returns the event to publish.
    /// Output from a child that is no longer current is dropped.
    fn record_log(&self, generation: u64, line: &str) -> Option<NgrokLogEvent> {
        let mut state = self.lock();
        if !is_current(&state, generation) {
            return None;
        }
        state.log.push_back(line.to_string());
        while state.log.len() > LOG_LINE_LIMIT {
            state.log.pop_front();
        }
        Some(NgrokLogEvent {
            line: line.to_string(),
            server_id: state.server_id.clone(),
        })
    }

    /// Records that the child of `generation` exited. The event keeps the
    /// server it belonged to, so the UI can match it.
    fn finish(&self, generation: u64) -> Option<NgrokStatusEvent> {
        let mut state = self.lock();
        if !is_current(&state, generation) {
            return None;
        }
        state.process = None;
        state.status = NgrokStatus::Stopped;
        state.url = None;
        let server_id = state.server_id.take();
        Some(NgrokStatusEvent {
            status: NgrokStatus::Stopped,
            url: None,
            server_id,
        })
    }
}

async fn read_output(shared: Arc<Shared>, generation: u64, stdout: ChildStdout, secret: String) {
    let mut lines = BufReader::new(stdout).lines();
    while let Ok(Some(raw)) = lines.next_line().await {
        let line = process::redact(&raw, &secret);
        if let Some(event) = shared.record_log(generation, &line) {
            shared.emit_log(event);
        }
        // Output that arrives after a stop was requested must not move the
        // status back up; the exit reports `Stopped`.
        if let Some(url) = process::tunnel_url(&line) {
            shared.publish_for(generation, |state| {
                if state.status == NgrokStatus::Stopping {
                    return false;
                }
                state.url = Some(url);
                state.status = NgrokStatus::Connected;
                true
            });
        }
        if let Some(message) = process::error_message(&line) {
            shared.publish_for(generation, |state| {
                if state.status == NgrokStatus::Stopping {
                    return false;
                }
                state.url = None;
                state.status = NgrokStatus::Error { message };
                true
            });
        }
    }
}

/// Stderr is drained so a full pipe cannot block the child. ngrok's user-facing
/// output stays on stdout.
async fn drain(stderr: ChildStderr) {
    let mut lines = BufReader::new(stderr).lines();
    while let Ok(Some(_)) = lines.next_line().await {}
}

async fn supervise_child(
    shared: Arc<Shared>,
    generation: u64,
    child: Child,
    control: mpsc::Receiver<process::Control>,
    exited: watch::Sender<bool>,
) {
    let _status = process::supervise(child, control).await;
    if let Some(event) = shared.finish(generation) {
        shared.emit_status(event);
    }
    let _ = exited.send(true);
}

fn managed_dir(data_dir: &Path) -> PathBuf {
    data_dir.join(MANAGED_DIR_NAME)
}

fn binary_file_name() -> &'static str {
    if cfg!(windows) {
        "ngrok.exe"
    } else {
        "ngrok"
    }
}

/// Checks a binary path the way [`installed_binary`] does. Returns the canonical path.
fn validate_binary(path: &Path, allowed_dir: &Path) -> Result<PathBuf, CoreError> {
    let invalid = |message: &str| CoreError::new(CoreErrorCode::NgrokBinaryInvalid, message);
    let metadata = match std::fs::symlink_metadata(path) {
        Ok(metadata) => metadata,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => {
            return Err(CoreError::new(
                CoreErrorCode::NgrokNotInstalled,
                "ngrok is not installed yet. Download it first.",
            ));
        }
        Err(_) => return Err(invalid("ngrok binary is unavailable")),
    };
    if is_link_or_reparse_point(&metadata) {
        return Err(invalid(
            "ngrok binary must not be a symbolic link or reparse point",
        ));
    }
    let canonical = path
        .canonicalize()
        .map_err(|_| invalid("ngrok binary is unavailable"))?;
    if !canonical.is_file() {
        return Err(invalid("ngrok path is not a file"));
    }

    // Compare canonical forms: on Windows `canonicalize` returns a verbatim
    // (`\\?\`) path that never starts with the plain app-data spelling.
    let allowed_metadata = std::fs::symlink_metadata(allowed_dir)
        .map_err(|_| invalid("Managed ngrok directory is unavailable"))?;
    if is_link_or_reparse_point(&allowed_metadata) || !allowed_metadata.is_dir() {
        return Err(invalid("Managed ngrok directory is not a real directory"));
    }
    let allowed = allowed_dir
        .canonicalize()
        .map_err(|_| invalid("Managed ngrok directory is unavailable"))?;
    if !canonical.starts_with(&allowed) {
        return Err(invalid(
            "ngrok binary must be located in the app-managed ngrok directory.",
        ));
    }

    let file_name = canonical
        .file_name()
        .and_then(|name| name.to_str())
        .map(str::to_ascii_lowercase)
        .ok_or_else(|| invalid("ngrok binary has no usable file name"))?;
    if file_name != "ngrok" && file_name != "ngrok.exe" {
        return Err(invalid("ngrok binary name must be ngrok"));
    }

    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let mode = std::fs::metadata(&canonical)
            .map_err(|_| invalid("Failed to read ngrok file metadata"))?
            .permissions()
            .mode();
        if mode & 0o111 == 0 {
            return Err(invalid("ngrok binary is not executable"));
        }
    }

    Ok(canonical)
}

#[cfg(test)]
mod tests;
