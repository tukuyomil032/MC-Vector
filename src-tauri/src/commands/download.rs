//! Tauri-side download policy. The verified-download engine lives in
//! `mcvector_core::download`; this module keeps the plugin download policy
//! stored through `tauri-plugin-store`.

use tauri::AppHandle;
use tauri_plugin_store::StoreExt;

fn hashless_plugin_download_is_allowed(config_value: Option<&serde_json::Value>) -> bool {
    matches!(config_value, Some(serde_json::Value::Bool(true)))
}

pub(crate) fn allows_unverified_plugin_downloads(app: &AppHandle) -> bool {
    let value = app
        .store("config.json")
        .ok()
        .and_then(|store| store.get("allowUnverifiedPluginDownloads"));
    hashless_plugin_download_is_allowed(value.as_ref())
}

#[tauri::command]
pub fn get_allow_unverified_plugin_downloads(app: AppHandle) -> bool {
    allows_unverified_plugin_downloads(&app)
}

#[tauri::command]
pub fn set_allow_unverified_plugin_downloads(app: AppHandle, enabled: bool) -> Result<(), String> {
    let store = app
        .store("config.json")
        .map_err(|error| format!("Failed to open application settings: {error}"))?;
    store.set(
        "allowUnverifiedPluginDownloads",
        serde_json::Value::Bool(enabled),
    );
    store
        .save()
        .map_err(|error| format!("Failed to save plugin download policy: {error}"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn hashless_download_policy_defaults_to_reject() {
        assert!(!hashless_plugin_download_is_allowed(None));
        assert!(!hashless_plugin_download_is_allowed(Some(
            &serde_json::json!("true")
        )));
        assert!(!hashless_plugin_download_is_allowed(Some(
            &serde_json::json!(false)
        )));
        assert!(hashless_plugin_download_is_allowed(Some(
            &serde_json::json!(true)
        )));
    }
}
