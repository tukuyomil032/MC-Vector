//! Tauri commands for the ngrok tunnel. The tunnel, the verified download and the
//! credential store live in mcvector-core, shared with the Native edition. This
//! module keeps the command names, arguments, results and event payloads that
//! the renderer already uses.

use std::sync::Arc;
use tauri::{AppHandle, Emitter, Manager, State};
use tauri_plugin_store::StoreExt;

use crate::state::secret_store::{
    OsSecretStore, SecretStore, SecretStoreError, TokenStatus, NGROK_TOKEN_KEY,
    PRODUCTION_APP_IDENTIFIER,
};
use mcvector_core::ngrok::{
    self, NgrokContext, NgrokLogEvent, NgrokObserver, NgrokRuntime, NgrokSnapshot, NgrokStatus,
    NgrokStatusEvent,
};

/// The app's one ngrok tunnel. Commands, the exit path and the event forwarder share it.
#[derive(Clone, Default)]
pub struct NgrokManager {
    runtime: NgrokRuntime,
}

impl NgrokManager {
    /// Sends tunnel status and log events to the renderer. Called once during setup.
    pub fn forward_events(&self, app: AppHandle) {
        let observer: Arc<dyn NgrokObserver> = Arc::new(RendererEvents(app));
        self.runtime.set_observer(Some(observer));
    }

    /// Stops the tunnel and refuses later starts. Used when the app quits or restarts.
    pub async fn shutdown(&self) -> Result<(), String> {
        self.runtime.shutdown().await.map_err(|error| error.message)
    }
}

#[derive(serde::Serialize, Clone)]
struct NgrokStatusPayload {
    status: String,
    url: Option<String>,
    #[serde(rename = "serverId")]
    server_id: Option<String>,
}

/// Renders core tunnel events as the Tauri events the renderer listens to.
struct RendererEvents(AppHandle);

impl NgrokObserver for RendererEvents {
    fn on_status(&self, event: NgrokStatusEvent) {
        let progress = match event.status {
            NgrokStatus::Downloading { progress } => Some(progress),
            _ => None,
        };
        let _ = self.0.emit(
            "ngrok-status-change",
            NgrokStatusPayload {
                status: event.status.wire_name().to_string(),
                url: event.url,
                server_id: event.server_id,
            },
        );
        if let Some(progress) = progress {
            let _ = self.0.emit(
                "ngrok-download-progress",
                serde_json::json!({ "progress": progress }),
            );
        }
    }

    fn on_log(&self, event: NgrokLogEvent) {
        let _ = self.0.emit(
            "ngrok-log",
            serde_json::json!({ "line": event.line, "serverId": event.server_id }),
        );
    }
}

/// The tunnel as the renderer's ServerSettings reads it on mount.
#[derive(serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct NgrokSnapshotPayload {
    status: &'static str,
    #[serde(skip_serializing_if = "Option::is_none")]
    progress: Option<u32>,
    url: Option<String>,
    server_id: Option<String>,
    recent_log: Vec<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    message: Option<String>,
}

impl From<NgrokSnapshot> for NgrokSnapshotPayload {
    fn from(snapshot: NgrokSnapshot) -> Self {
        let (progress, message) = match &snapshot.status {
            NgrokStatus::Downloading { progress } => (Some(*progress), None),
            NgrokStatus::Error { message } => (None, Some(message.clone())),
            _ => (None, None),
        };
        Self {
            status: snapshot.status.wire_name(),
            progress,
            url: snapshot.url,
            server_id: snapshot.server_id,
            recent_log: snapshot.recent_log,
            message,
        }
    }
}

fn ngrok_context(app: &AppHandle) -> Result<NgrokContext, String> {
    let data_dir = app
        .path()
        .app_data_dir()
        .map_err(|_| "Failed to resolve app data directory".to_string())?;
    Ok(NgrokContext {
        data_dir,
        secrets: Arc::new(OsSecretStore::new(&app.config().identifier)),
    })
}

#[tauri::command]
pub fn get_ngrok_snapshot(state: State<'_, NgrokManager>) -> NgrokSnapshotPayload {
    state.runtime.snapshot().into()
}

/// Starts the tunnel. A missing binary is downloaded first, with progress events.
#[tauri::command]
pub async fn start_ngrok(
    app: AppHandle,
    state: State<'_, NgrokManager>,
    protocol: String,
    port: u16,
    server_id: String,
) -> Result<(), String> {
    let context = ngrok_context(&app)?;
    migrate_legacy_ngrok_token(&app, context.secrets.as_ref())?;
    state
        .runtime
        .ensure_and_start(&context, &protocol, port, &server_id)
        .await
        .map_err(|error| error.message)
}

#[tauri::command]
pub async fn stop_ngrok(state: State<'_, NgrokManager>) -> Result<(), String> {
    state.runtime.stop().await.map_err(|error| error.message)
}

#[tauri::command]
pub async fn download_ngrok(
    app: AppHandle,
    state: State<'_, NgrokManager>,
) -> Result<String, String> {
    let context = ngrok_context(&app)?;
    let path = state
        .runtime
        .install(&context)
        .await
        .map_err(|error| error.message)?;
    Ok(path.to_string_lossy().into_owned())
}

#[tauri::command]
pub fn is_ngrok_installed(app: AppHandle) -> Result<bool, String> {
    let data_dir = app
        .path()
        .app_data_dir()
        .map_err(|_| "Failed to resolve app data directory".to_string())?;
    Ok(ngrok::is_installed(&data_dir))
}

#[derive(serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct NgrokTokenStatus {
    configured: bool,
}

#[tauri::command]
pub fn get_ngrok_token_status(app: AppHandle) -> Result<NgrokTokenStatus, String> {
    let context = ngrok_context(&app)?;
    migrate_legacy_ngrok_token(&app, context.secrets.as_ref())?;
    let configured = match context
        .secrets
        .status(NGROK_TOKEN_KEY)
        .map_err(|error| error.to_string())?
    {
        TokenStatus::Present => true,
        TokenStatus::Missing => false,
        // A refused store is not an empty one.
        TokenStatus::AccessDenied => return Err(SecretStoreError::AccessDenied.to_string()),
    };
    Ok(NgrokTokenStatus { configured })
}

#[tauri::command]
pub fn set_ngrok_token(app: AppHandle, token: String) -> Result<(), String> {
    let context = ngrok_context(&app)?;
    ngrok::token::set(context.secrets.as_ref(), &token).map_err(|error| error.message)?;
    migrate_legacy_ngrok_token(&app, context.secrets.as_ref())
}

#[tauri::command]
pub fn clear_ngrok_token(app: AppHandle) -> Result<(), String> {
    let context = ngrok_context(&app)?;
    ngrok::token::clear(context.secrets.as_ref()).map_err(|error| error.message)?;
    if app.config().identifier != PRODUCTION_APP_IDENTIFIER {
        return Ok(());
    }
    let store = app
        .store("config.json")
        .map_err(|error| format!("Failed to open legacy credential store: {error}"))?;
    store.delete("ngrokToken");
    store
        .save()
        .map_err(|error| format!("Failed to save credential removal: {error}"))
}

/// Moves the token from the legacy plaintext `config.json` key into the
/// credential store, once. The legacy key is deleted only after the store holds
/// the token. A refused store is an error, so the legacy value survives it.
fn migrate_legacy_ngrok_token(app: &AppHandle, secrets: &dyn SecretStore) -> Result<(), String> {
    if app.config().identifier != PRODUCTION_APP_IDENTIFIER {
        return Ok(());
    }

    let store = app
        .store("config.json")
        .map_err(|error| format!("Failed to open legacy credential store: {error}"))?;
    let legacy = store
        .get("ngrokToken")
        .and_then(|value| value.as_str().map(str::to_owned));
    let Some(legacy) = legacy.filter(|value| !value.trim().is_empty()) else {
        return Ok(());
    };
    if secrets
        .get(NGROK_TOKEN_KEY)
        .map_err(|error| error.to_string())?
        .is_none()
    {
        ngrok::token::set(secrets, &legacy).map_err(|error| error.message)?;
    }
    store.delete("ngrokToken");
    store
        .save()
        .map_err(|error| format!("Failed to save legacy credential migration: {error}"))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn snapshot_payload_keeps_the_renderer_wire_names() {
        let connected = serde_json::to_value(NgrokSnapshotPayload::from(NgrokSnapshot {
            status: NgrokStatus::Connected,
            url: Some("tcp://0.tcp.ngrok.io:12345".into()),
            server_id: Some("server-1".into()),
            recent_log: vec!["line".into()],
        }))
        .unwrap();
        assert_eq!(
            connected,
            serde_json::json!({
                "status": "connected",
                "url": "tcp://0.tcp.ngrok.io:12345",
                "serverId": "server-1",
                "recentLog": ["line"],
            })
        );

        let downloading = serde_json::to_value(NgrokSnapshotPayload::from(NgrokSnapshot {
            status: NgrokStatus::Downloading { progress: 42 },
            url: None,
            server_id: Some("server-1".into()),
            recent_log: Vec::new(),
        }))
        .unwrap();
        assert_eq!(downloading["status"], "downloading");
        assert_eq!(downloading["progress"], 42);

        let failed = serde_json::to_value(NgrokSnapshotPayload::from(NgrokSnapshot {
            status: NgrokStatus::Error {
                message: "authentication failed".into(),
            },
            url: None,
            server_id: None,
            recent_log: Vec::new(),
        }))
        .unwrap();
        assert_eq!(failed["status"], "error");
        assert_eq!(failed["message"], "authentication failed");
        assert!(failed.get("progress").is_none());
    }

    #[test]
    fn status_payload_keeps_the_event_shape_with_a_camel_case_server_id() {
        let payload = serde_json::to_value(NgrokStatusPayload {
            status: "stopped".into(),
            url: None,
            server_id: Some("server-1".into()),
        })
        .unwrap();
        assert_eq!(
            payload,
            serde_json::json!({ "status": "stopped", "url": null, "serverId": "server-1" })
        );
    }
}
