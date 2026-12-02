use std::collections::{BTreeMap, HashMap};

use serde::Deserialize;
use serde_json::Value;
use tauri::{AppHandle, Manager, State};

use mcvector_core::properties::{
    get_server_properties_compat as core_get_server_properties,
    save_server_properties_compat as core_save_server_properties,
};
use mcvector_core::proxy_network::{self as core_proxy, ProxyBackendPort};

use super::server_registry::ServerRegistry;
use crate::state::operation_manager::ServerOperationManager;

#[derive(Clone, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProxyNetworkRequest {
    pub proxy_software: String,
    pub proxy_port: u16,
    pub backend_server_ids: Vec<String>,
}

#[tauri::command]
pub async fn get_server_properties(
    app: AppHandle,
    registry: State<'_, ServerRegistry>,
    operations: State<'_, ServerOperationManager>,
    server_id: String,
) -> Result<BTreeMap<String, Value>, String> {
    let server_id = server_id.trim().to_string();
    let app_data_dir = app
        .path()
        .app_data_dir()
        .map_err(|error| error.to_string())?;
    let registry = registry.inner().clone();
    let snapshot =
        core_get_server_properties(operations.inner(), app_data_dir, registry, server_id)
            .await
            .map_err(|error| error.to_string())?;
    Ok(snapshot
        .entries
        .into_iter()
        .map(|entry| (entry.key, tauri_property_value(&entry.value)))
        .collect())
}

#[tauri::command]
pub async fn save_server_properties(
    app: AppHandle,
    registry: State<'_, ServerRegistry>,
    operations: State<'_, ServerOperationManager>,
    server_id: String,
    updates: HashMap<String, Value>,
) -> Result<Option<u16>, String> {
    let server_id = server_id.trim().to_string();
    let app_data_dir = app
        .path()
        .app_data_dir()
        .map_err(|error| error.to_string())?;
    let registry = registry.inner().clone();
    let updates = updates
        .into_iter()
        .map(|(key, value)| property_value_to_string(value).map(|value| (key, value)))
        .collect::<Result<HashMap<_, _>, _>>()?;
    core_save_server_properties(
        operations.inner(),
        app_data_dir,
        registry,
        server_id,
        updates,
    )
    .await
    .map_err(|error| error.to_string())
}

fn property_value_to_string(value: Value) -> Result<String, String> {
    match value {
        Value::String(value) => Ok(value),
        Value::Bool(value) => Ok(value.to_string()),
        Value::Number(value) => Ok(value.to_string()),
        _ => Err("Property values must be strings, numbers, or booleans".to_string()),
    }
}

fn tauri_property_value(value: &str) -> Value {
    match value {
        "true" => return Value::Bool(true),
        "false" => return Value::Bool(false),
        _ => {}
    }

    if let Ok(integer) = value.parse::<i64>() {
        let number = serde_json::Number::from(integer);
        if number.to_string() == value {
            return Value::Number(number);
        }
    }
    if let Ok(integer) = value.parse::<u64>() {
        let number = serde_json::Number::from(integer);
        if number.to_string() == value {
            return Value::Number(number);
        }
    }
    if let Ok(float) = value.parse::<f64>() {
        if let Some(number) = serde_json::Number::from_f64(float) {
            if number.to_string() == value {
                return Value::Number(number);
            }
        }
    }
    Value::String(value.to_string())
}

#[tauri::command]
pub async fn configure_proxy_network(
    app: AppHandle,
    registry: State<'_, ServerRegistry>,
    operations: State<'_, ServerOperationManager>,
    request: ProxyNetworkRequest,
) -> Result<Vec<ProxyBackendPort>, String> {
    let app_data_dir = app
        .path()
        .app_data_dir()
        .map_err(|error| error.to_string())?;
    let registry = registry.inner().clone();
    core_proxy::configure_proxy_network(
        operations.inner(),
        app_data_dir,
        registry,
        request.proxy_software,
        request.proxy_port,
        request.backend_server_ids,
    )
    .await
    .map_err(|error| error.message)
}

#[cfg(test)]
mod tests {
    use super::tauri_property_value;
    use serde_json::Value;

    #[test]
    fn tauri_value_conversion_preserves_false_and_noncanonical_numeric_text() {
        assert_eq!(tauri_property_value("false"), Value::Bool(false));
        assert_eq!(tauri_property_value("true"), Value::Bool(true));
        assert_eq!(tauri_property_value("25565"), Value::from(25565));
        assert_eq!(
            tauri_property_value("0042"),
            Value::String("0042".to_string())
        );
        assert_eq!(
            tauri_property_value("1.50"),
            Value::String("1.50".to_string())
        );
        assert_eq!(
            tauri_property_value("1.5"),
            Value::Number(serde_json::Number::from_f64(1.5).unwrap())
        );
    }
}
