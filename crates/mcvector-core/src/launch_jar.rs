//! Which jar in `servers/<serverId>` starts the server.
//!
//! Jars installed by MC-Vector have a fixed name ([`default_launch_jar`]).
//! An imported server keeps the jar it came with, so its name is recorded in
//! the profile: the folder can hold other jars, such as the vanilla
//! `server.jar` next to `fabric-server-launch.jar`.

use std::path::Path;

use serde_json::Value;

use crate::managed_path::is_link_or_reparse_point;
use crate::registry::MinecraftServer;
use crate::server_import::detect_import_software;

/// The profile key, kept with the fields older versions pass through unchanged.
const LAUNCH_JAR_KEY: &str = "launchJar";

/// Remembers the jar that starts `server`.
pub fn record_launch_jar(server: &mut MinecraftServer, jar_name: String) {
    server
        .extra
        .insert(LAUNCH_JAR_KEY.to_owned(), Value::String(jar_name));
}

/// Goes back to the fixed name, after MC-Vector installed its own jar.
pub fn clear_launch_jar(server: &mut MinecraftServer) {
    server.extra.remove(LAUNCH_JAR_KEY);
}

/// The file name MC-Vector gives a server's jar.
pub fn default_launch_jar(software: &str) -> &'static str {
    if software.eq_ignore_ascii_case("forge") {
        "forge-server.jar"
    } else {
        "server.jar"
    }
}

/// The jar to start: the recorded one, then the fixed name, then the server
/// jar found in the folder. Without any, the fixed name, for the error message.
pub fn launch_jar(server: &MinecraftServer, directory: &Path) -> String {
    let default = default_launch_jar(&server.software);
    let recorded = server.extra.get(LAUNCH_JAR_KEY).and_then(Value::as_str);
    recorded
        .into_iter()
        .chain([default])
        .find(|name| is_jar_in(directory, name))
        .map(str::to_owned)
        .or_else(|| find_server_jar(directory))
        .unwrap_or_else(|| default.to_owned())
}

/// The server jar at the top of `directory`.
pub fn find_server_jar(directory: &Path) -> Option<String> {
    let names = std::fs::read_dir(directory)
        .ok()?
        .filter_map(Result::ok)
        .filter_map(|entry| entry.file_name().into_string().ok())
        .filter(|name| is_jar_in(directory, name))
        .collect();
    choose_server_jar(names)
}

/// Picks the server jar from the jars of a folder: one that names its software
/// wins, then the first by name. An installer is picked only when there is
/// nothing else, and `bundler.jar` never.
pub fn choose_server_jar(mut names: Vec<String>) -> Option<String> {
    names.retain(|name| name != "bundler.jar");
    names.sort_by_cached_key(|name| {
        (
            name.to_ascii_lowercase().contains("installer"),
            detect_import_software(name).is_none(),
            name.clone(),
        )
    });
    names.into_iter().next()
}

/// True for a real `.jar` file directly in `directory`.
fn is_jar_in(directory: &Path, name: &str) -> bool {
    name.to_ascii_lowercase().ends_with(".jar")
        && !name.contains(['/', '\\'])
        && std::fs::symlink_metadata(directory.join(name))
            .is_ok_and(|metadata| metadata.is_file() && !is_link_or_reparse_point(&metadata))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn server(software: &str) -> MinecraftServer {
        serde_json::from_value(serde_json::json!({
            "id": "server-1", "name": "Test", "version": "1.21.4", "software": software,
            "port": 25565, "memory": 2048, "path": "/servers/server-1"
        }))
        .unwrap()
    }

    fn folder(names: &[&str]) -> tempfile::TempDir {
        let directory = tempfile::tempdir().unwrap();
        for name in names {
            std::fs::write(directory.path().join(name), b"jar").unwrap();
        }
        directory
    }

    #[test]
    fn installed_jars_have_a_fixed_name() {
        let paper = folder(&["server.jar", "paper-1.20.jar"]);
        assert_eq!(launch_jar(&server("Paper"), paper.path()), "server.jar");
        let forge = folder(&["server.jar", "forge-server.jar"]);
        assert_eq!(
            launch_jar(&server("Forge"), forge.path()),
            "forge-server.jar"
        );
    }

    #[test]
    fn the_recorded_jar_wins_until_it_is_cleared_or_gone() {
        let directory = folder(&["server.jar", "fabric-server-launch.jar"]);
        let mut fabric = server("Fabric");
        record_launch_jar(&mut fabric, "fabric-server-launch.jar".into());
        assert_eq!(
            launch_jar(&fabric, directory.path()),
            "fabric-server-launch.jar"
        );

        std::fs::remove_file(directory.path().join("fabric-server-launch.jar")).unwrap();
        assert_eq!(launch_jar(&fabric, directory.path()), "server.jar");

        let directory = folder(&["server.jar", "fabric-server-launch.jar"]);
        clear_launch_jar(&mut fabric);
        assert_eq!(launch_jar(&fabric, directory.path()), "server.jar");
    }

    #[test]
    fn a_server_imported_before_the_name_was_recorded_starts_with_its_own_jar() {
        let directory = folder(&["paper-1.21.4-123.jar", "bundler.jar", "notes.txt"]);
        assert_eq!(
            launch_jar(&server("Paper"), directory.path()),
            "paper-1.21.4-123.jar"
        );
        assert_eq!(
            launch_jar(&server("Paper"), folder(&[]).path()),
            "server.jar"
        );
    }

    #[test]
    fn a_recorded_path_outside_the_folder_is_ignored() {
        let directory = folder(&["server.jar", "outside.jar"]);
        let inner = directory.path().join("inner");
        std::fs::create_dir(&inner).unwrap();
        std::fs::write(inner.join("server.jar"), b"jar").unwrap();
        let mut changed = server("Paper");
        record_launch_jar(&mut changed, "../outside.jar".into());
        assert_eq!(launch_jar(&changed, &inner), "server.jar");
    }

    #[cfg(unix)]
    #[test]
    fn links_are_not_server_jars() {
        let directory = folder(&["real.txt"]);
        std::os::unix::fs::symlink(
            directory.path().join("real.txt"),
            directory.path().join("paper.jar"),
        )
        .unwrap();
        assert_eq!(find_server_jar(directory.path()), None);
    }

    #[test]
    fn an_installer_is_the_last_choice() {
        let names = |names: &[&str]| names.iter().map(|name| (*name).to_owned()).collect();
        assert_eq!(
            choose_server_jar(names(&[
                "forge-1.16.5-36.2.34-installer.jar",
                "forge-1.16.5-36.2.34.jar",
                "minecraft_server.1.16.5.jar",
            ]))
            .as_deref(),
            Some("forge-1.16.5-36.2.34.jar")
        );
        assert_eq!(
            choose_server_jar(names(&["neoforge-21.1.77-installer.jar"])).as_deref(),
            Some("neoforge-21.1.77-installer.jar")
        );
        assert_eq!(choose_server_jar(names(&["bundler.jar"])), None);
    }

    #[test]
    fn the_recorded_name_survives_saving_the_profile() {
        let mut imported = server("Paper");
        record_launch_jar(&mut imported, "paper.jar".into());
        let json = serde_json::to_string(&imported).unwrap();
        let read: MinecraftServer = serde_json::from_str(&json).unwrap();
        assert_eq!(read.extra["launchJar"], "paper.jar");
    }
}
