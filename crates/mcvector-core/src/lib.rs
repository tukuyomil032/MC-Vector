//! Shared domain core for MC-Vector.
//!
//! Both the Tauri edition (`src-tauri`) and the Native SwiftUI edition (via
//! `mcvector-ffi`) depend on this crate. It must never depend on `tauri` or any
//! `tauri-plugin-*` crate.

pub mod backups;
pub mod config;
pub mod console_line;
pub mod download;
pub mod error;
pub mod eula;
pub mod external_copy;
pub mod instance_lock;
pub mod java;
pub mod java_policy;
pub mod launch_jar;
pub mod lifecycle;
pub mod managed_files;
pub mod managed_path;
pub mod metric_history;
pub mod nbt_view;
pub mod ngrok;
pub mod operations;
pub mod paths;
pub mod players;
pub mod plugins;
pub mod properties;
pub mod proxy_network;
pub mod recovery_record;
pub mod registry;
pub mod secret_store;
pub mod server_creation;
pub mod server_import;
pub mod server_jar;
pub mod server_process;
pub mod server_settings;
pub mod server_stdout;
pub mod server_upgrade;
pub mod shutdown;
#[cfg(test)]
mod test_http;
