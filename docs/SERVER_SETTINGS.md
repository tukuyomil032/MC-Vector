# Server settings

How a server's settings and its `server.properties` are edited and saved, and how its Minecraft version or software is changed. [All documents](README.md)

The pages are part of the Settings window. Their code is in `native/Sources/MCVector/GeneralSettings/` and `native/Sources/MCVector/Properties/`. The core checks and saves everything in `server_settings.rs`, `properties.rs` and `server_upgrade/`. The window itself is described in [SETTINGS.md](SETTINGS.md).

- [Entry points](#entry-points)
- [Who does what](#who-does-what)
- [Two halves, one save](#two-halves-one-save)
- [Settings of a server](#settings-of-a-server)
- [Automatic restart and notifications](#automatic-restart-and-notifications)
- [server.properties](#serverproperties)
- [Changing version or software](#changing-version-or-software)
- [Storage](#storage)
- [Limits](#limits)
- [Rules to keep](#rules-to-keep)
- [Tests](#tests)

## Entry points

| Action | Where |
|---|---|
| Open the settings of the selected server | `⌘;`, the gear in the toolbar |
| Open its `server.properties` pages | Command palette, the Settings sidebar |
| Save | `⌘S` or the bar at the bottom, which appears with the first change |
| Change version or software | "Version" on the Server page |
| Edit `server.properties` as text | Files view, see [EDITOR.md](EDITOR.md) |

## Who does what

### Swift

The files are under `native/Sources/MCVector/`.

| Type | File | Role |
|---|---|---|
| `GeneralSettingsModel` | `GeneralSettings/GeneralSettingsModel.swift` | Saved settings, the edited copy and saving. |
| `GeneralSettingsPage` | `GeneralSettings/GeneralSettingsPages.swift` | The rows, grouped by `GeneralSettingsCategory`. |
| `GeneralSettingsRules` | `GeneralSettings/GeneralSettingsPages.swift` | Texts about Java, without a view. |
| `JvmPreset` | `GeneralSettings/GeneralSettingsPages.swift` | The presets Aikar's flags and ZGC. |
| `UpgradeWizard`, `UpgradeWizardModel` | `GeneralSettings/` | The sheet that changes the version, and its steps. |
| `PropertiesLayout` | `Properties/PropertiesLayout.swift` | Reads which keys exist and how each is edited. |
| `PropertiesModel` | `Properties/PropertiesModel.swift` | Values, changed keys and saving. |
| `PropertiesPage`, `PropertyRow` | `Properties/PropertiesPages.swift` | One page and one row. |
| `SettingsWindow` | `Settings/SettingsWindow.swift` | Holds both models and saves them together. |

### Rust

The modules are under `crates/mcvector-core/src/`.

| Module | Role |
|---|---|
| `server_settings.rs` | Checks and saves the settings of a server. |
| `properties.rs` | Parses `server.properties` and changes single lines. |
| `server_jar.rs` | Finds official downloads for Paper, LeafMC, Vanilla and Fabric. |
| `server_upgrade/mod.rs` | `ServerJarUpgrader`: candidates, plan and installation. |
| `server_upgrade/journal.rs` | Swaps the JAR step by step, so that a crash can be undone. |
| `server_upgrade/detection.rs` | Reads the version out of a JAR. |
| `server_upgrade/versions.rs` | Compares Minecraft versions. |

## Two halves, one save

The window shows one Save button for both halves. `GeneralSettingsModel` and `PropertiesModel` each know whether they have changes.

```mermaid
sequenceDiagram
    participant U as User
    participant W as SettingsWindow
    participant C as CoreClient
    participant P as server.properties

    U->>W: Save
    W->>C: updateServerSettings, if changed
    C->>P: server-port, if the port changed
    C-->>W: saved settings, restartRequired
    W->>C: saveServerProperties, if changed
    C->>P: only the changed keys
    C-->>W: portChangedTo, if the port changed
    W->>W: read the other half again
```

- **The port is in both places.** Whichever side changes it, the core updates the other, so that the server list and the file agree.
- **The settings are saved first**, because their port change also writes the file that the second half then reads.
- **Another server, or closing the window, asks first** when there are unsaved changes: save, discard or cancel. Quitting the app asks too, whether to discard them.
- **Saving works while the server runs.** The message then says that a restart is needed.

## Settings of a server

| Page | Groups |
|---|---|
| Server | Name, profile and group, software and version, folder, Java, memory and port, JVM arguments |
| Automation | Automatic restart, automatic backup, notifications |
| Public Access | The ngrok tunnel, which has nothing to save. See [NETWORK.md](NETWORK.md). |

- **A group name** puts servers with the same name together in the sidebar.
- **Software and version are read-only here.** A save that changes them is refused with `server.version_locked`, because only the wizard also replaces the JAR.
- **Java** can be Automatic, an installed runtime, Java from `PATH` or a picked file. Under Automatic, the row says which Java the next start uses. See [JAVA.md](JAVA.md).
- **Memory** is used for both `-Xms` and `-Xmx`. The bar below it compares the value with the memory of the Mac.
- **Changes to Java, memory, port and JVM arguments need a restart.** `restartRequired` compares the saved values and does not look at whether the server runs.
- **Automatic backups** are explained in [BACKUPS.md](BACKUPS.md).

Values that a server does not have yet:

| Setting | Default |
|---|---|
| Java | Automatic |
| Automatic restart | Off, at most 3 times, after 5 seconds |
| Automatic backup | Off, every 60 minutes, or at 03:00 on Sunday for daily and weekly |
| Backups to keep | No limit by number or age |
| Notify on crash | On |
| Notify on start, on high CPU | Off, threshold 90 % |

## Automatic restart and notifications

- **A server that goes down by itself starts again** when automatic restart is on. That includes a clean exit that nobody asked for. A stop with the button or with `stop` in the console never leads to a restart.
- **The delay** starts after the crash, and a message shows the attempt and the limit.
- **The count starts over** after the server ran for a minute, and with every start or stop by the user.
- **After the last attempt** a message says so, and the server stays stopped.
- **Starting or stopping by hand** ends a waiting restart.
- **Notifications** are posted only while the app is in the background. On crash, on start and on high CPU are separate switches per server.

## server.properties

`native/Resources/PropertiesLayout.json` lists the keys with their control (`text`, `secret`, `toggle`, `number`, `choice`), limits, choices and labels. `PropertiesGroup.sections` decides the page and the group.

| Page | Groups |
|---|---|
| Game | Rules, play, spawn and idle, permissions, other |
| World | World, distances, generation, data packs, text filter |
| Network | Connection, joining, traffic, status, RCON, query |
| Management | Management server, TLS, resource pack and its prompt |

- **Only changed keys are written.** `patch_properties` replaces the value in its line and leaves comments, order, unknown keys and line endings as they are.
- **A key that the file does not have** shows the default of the bundled schema, which the file editor uses too. It is written only after a change.
- **Keys are shown for the server's version.** A key that this version does not know is hidden, unless the file contains it.
- **A missing file is not an error.** The pages show the defaults, and saving creates the file.
- **Numbers outside the limits** show the limit below the field and are brought back into range on saving.
- **Secrets**, such as the RCON password, stay hidden until the user reveals them.
- **Previews** show the message of the day as in the server list, the game mode, and the view distance as a map of chunks.

## Changing version or software

```mermaid
flowchart TD
    A["Choose<br/>software and version"] --> B["prepareServerJarUpgrade<br/>makes a plan"]
    B --> C{Backup}
    C -- "make one" --> D["Full backup"]
    C -- "skip, only for an update<br/>of the same software" --> E
    D --> E["executeServerJarUpgrade"]
    E --> F[Download and verify]
    F --> G["Swap the JAR through the journal"]
    G --> H[Update the registry]
    H --> I[Done]
```

- **The server must be stopped.** The core refuses a running one.
- **Versions come from the provider**, newest first. Older ones are in a group of their own.
- **Software can change within its family.** Paper and LeafMC can replace each other and Purpur, Folia, Spigot, CraftBukkit, Pufferfish and Bukkit. Vanilla and the proxies only change their version or stay as they are.
- **Software without a checksum cannot be installed here.** For Fabric, Forge and NeoForge the user replaces the JAR by hand.
- **A backup can be skipped only for an update.** An older version or other software always needs one, because the world may not survive the change.
- **A development build** is offered only when the version has no stable one, and the user has to allow it.
- **Java is checked in the first step.** If the new version needs a newer one, the wizard installs it. A server that is not on Automatic is switched to it.
- **A plan lasts 5 minutes and works once.** It holds the file, the size, the checksum and the needed Java. If the backup took longer, the wizard makes a new plan by itself.
- **Cancel works until the swap begins.** The old JAR stays in place until then.
- **After the swap** the core removes `versions/<old>` and `cache/mojang_<old>.jar` of Paper-like servers. Worlds, settings and plugins are not touched.

### If the app ends during the swap

Each stage is written to the registry's journal before the next file operation. At the next launch, `CoreClient.start` finishes or undoes the change before any server can start. If neither is possible, the server is marked as unavailable and its files stay where they are.

### The version in the JAR

`detection.rs` reads small metadata entries of the JAR without unpacking it. If that version differs from the registered one, the Version row says so and offers to take over the real one (`syncVersionFromJar`). Both numbering styles work, `1.21.4` and `26.1`.

## Storage

Paths are relative to the data folder. [STRUCTURE.md](STRUCTURE.md#where-data-is-saved) says where it is.

| Path | Content |
|---|---|
| `server-registry.sqlite3` | The settings of each server and the journal of a running JAR change |
| `servers/<uuid>/server.properties` | Minecraft's own settings |
| `servers/<uuid>/server.jar` | The JAR after a change of version |

## Limits

| What | Value | Checked in |
|---|---|---|
| Name | 1 to 128 bytes, without `/`, `\`, `:` and control characters | `server_settings.rs` |
| Profile and group name | At most 128 bytes | `server_settings.rs` |
| Memory | 1 GB to 64 GB | `server_settings.rs` |
| Port | 1 to 65535 | `server_settings.rs` |
| Automatic restarts | 0 to 20, after 1 to 300 seconds | `server_settings.rs` |
| Backup interval | 1 to 1,440 minutes | `server_settings.rs` |
| Backups to keep | 0 to 999, and 0 to 365 days. 0 means no limit. | `server_settings.rs` |
| CPU threshold | 1 to 100 % | `server_settings.rs` |
| `server.properties` | 1 MB, 16 KB per value | `MAX_PROPERTIES_BYTES`, `MAX_PROPERTIES_VALUE_BYTES` |
| A plan | 5 minutes | `PLAN_TTL` |

A memory value outside the range from an older version is kept as long as it is not changed.

## Rules to keep

- **Patch `server.properties`, never write it anew.** Users and plugins keep comments and unknown keys in it.
- **Restore the file when the registry fails.** They are two stores, so `server_settings.rs` puts the old bytes back if the second step fails.
- **Keep fields of the Tauri edition that the form does not show.** `backupRestartAfterSafeBackup` is one of them, and leaving it out keeps the saved value.
- **Change a version only through the wizard's functions.** They keep the JAR, the registry and the journal together.
- **Change `PropertiesLayout.json` and the schema together.** The layout says how a key is edited. The schema in `native/Resources/ConfigSchemas/` has its default and its versions.
- **Add a new key to `PropertiesGroup.sections`.** Otherwise it lands in the last group of its page.
- **Add a new row to `GeneralSettingsCategory.sections`**, so that the search of the window finds it.

## Tests

| What | Where |
|---|---|
| Settings model, pages and wizard | `native/Tests/MCVectorTests/GeneralSettings/` |
| Layout, values and limits of `server.properties` | `native/Tests/MCVectorTests/Properties/` |
| Checking and saving | `crates/mcvector-core/src/server_settings.rs`, `crates/mcvector-core/src/properties.rs` |
| Plans, swap, recovery and detection | `crates/mcvector-core/src/server_upgrade/` |
| Closing with unsaved settings in the running app | `VERIFY-close-unsaved-settings` |

Run one group with `native/test.sh --swift-only --filter PropertiesModelTests`, or `cargo test -p mcvector-core server_upgrade`.

Related: [SETTINGS.md](SETTINGS.md), [SERVERS.md](SERVERS.md), [JAVA.md](JAVA.md), [BACKUPS.md](BACKUPS.md), [EDITOR.md](EDITOR.md).
