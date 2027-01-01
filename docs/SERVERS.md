# Servers

How MC-Vector Native creates, imports, starts, watches, stops and deletes a Minecraft server. [All documents](README.md)

The views and their state are in `native/Sources/MCVector/` (`AddServer/`, `Runtime/`, `Console/`, `Dashboard/`). The work is done by the Rust core in `crates/mcvector-core/src/`, which the Tauri edition uses too. `crates/mcvector-ffi/src/lib.rs` connects the two.

- [Entry points](#entry-points)
- [Who does what](#who-does-what)
- [Creating a server](#creating-a-server)
- [Importing a folder](#importing-a-folder)
- [Cloning, templates and deleting](#cloning-templates-and-deleting)
- [Starting](#starting)
- [Stopping, restarting and quitting](#stopping-restarting-and-quitting)
- [Status](#status)
- [Console](#console)
- [Dashboard and metrics](#dashboard-and-metrics)
- [Storage](#storage)
- [Limits](#limits)
- [Rules to keep](#rules-to-keep)
- [Tests](#tests)

## Entry points

| Action | Where |
|---|---|
| Add a server | Sidebar, or "Add server" in the command palette (`⌘K`). Both open `AddServerChoiceSheet`. |
| Start, stop, restart | Toolbar, command palette, Files view, AI assistant |
| Start or stop the selected server | `⌘⇧S`, also while another app is in front |
| Restart the selected server | `⌘⇧R`, also while another app is in front |
| Clone, save as template, delete | Context menu of a server in the sidebar |
| Quit | `⌘Q` or closing the last window. Both ask first while a server is running. |

Every start, stop and restart goes through `ServerRuntime`, including the assistant's (`RuntimeServerControl`). A new entry point should call it too, because the EULA and Java questions live there.

## Who does what

### Swift

The files are under `native/Sources/`.

| Type | File | Role |
|---|---|---|
| `ServerRuntime` | `MCVector/Runtime/ServerRuntime.swift` | Live status, console lines and metrics of all servers, and the start, stop and restart actions. |
| `CreateServerModel` | `MCVector/AddServer/CreateServerModel.swift` | Fields, validation and progress of the create sheet. |
| `ImportServerModel` | `MCVector/AddServer/ImportServerModel.swift` | The same for the import sheet, plus the picked folder's token. |
| `ServerActions` | `MCVector/App/ServerActions.swift` | Clone, template and delete, with their confirmations and messages. |
| `ServerEulaSheet` | `MCVector/Runtime/ServerEulaSheet.swift` | Asks for the Minecraft EULA and saves the answer. |
| `QuitConfirmation` | `MCVector/Runtime/QuitConfirmation.swift` | The questions before quitting. |
| `ConsoleFilter` | `MCVector/Console/ConsoleFilter.swift` | Console rules without a view: level filter, search, pins. `CommandHistory` is in the same file. |
| `ConsoleFollowing` | `MCVector/Console/ConsoleFollowing.swift` | Decides whether the log stays at the newest line. |
| `MetricChart` | `MCVector/Dashboard/MetricChart.swift` | One live chart of the last 60 seconds. |
| `CoreClient` | `MCVectorCore/CoreClient.swift` | The Swift API of the core. Views never call the generated bindings. |

### Rust

The modules are under `crates/mcvector-core/src/`.

| Module | Role |
|---|---|
| `server_creation.rs` | Validates a request, makes the folder, installs the JAR and registers the server. |
| `server_jar.rs` | Finds the official download and its checksum. |
| `server_import.rs` | Reads a picked folder, then copies it. |
| `lifecycle.rs` | Clone and delete. |
| `server_process.rs` | `ServerManager`: starts, watches and stops the Java processes. |
| `eula.rs` | Reads and writes `eula.txt`. |
| `java_policy.rs` | Which Java executables and JVM arguments are allowed. |
| `metric_history.rs` | The 60-second window of CPU, memory and TPS. |
| `console_line.rs` | Removes color codes and finds the level of a line. |
| `operations.rs` | Locks that keep two operations off the same server. |
| `registry.rs` | The list of servers and templates, in SQLite. |

## Creating a server

The sheet starts with Paper, port `25565` and 4 GB of memory. The list of Minecraft versions comes from `native/Resources/minecraft-versions.json`, which `native/scripts/sync-versions.ts` generates.

```mermaid
flowchart TD
    A[CreateServerSheet] --> B["CoreClient.createServer"]
    B --> C{"build_profile<br/>valid?"}
    C -- no --> X[Error, nothing written]
    C -- yes --> D["Create servers/UUID"]
    D --> E{Software installs itself?}
    E -- "Paper, LeafMC, Vanilla" --> F[Look up, download and verify the JAR]
    E -- others --> G[No JAR]
    F --> H[Add to the registry]
    G --> H
    H --> I[Select the new server]
    F -- error or cancel --> R["Remove servers/UUID"]
    H -- error --> R
```

- **Validation runs before anything is written.** `build_profile` checks the name, software, version, port and memory.
- **Names** are 1 to 128 characters of `A-Z`, `a-z`, `0-9`, `_` and `-`. Imported servers may use anything except `/`, `\`, `:` and control characters.
- **Three kinds of software install themselves**: Paper, LeafMC and Vanilla. For the others, `jarInstalled` is false and the user puts the JAR into the folder.
- **Fabric is not installed automatically**, although its download can be found, because Fabric publishes no checksum. A JAR without a checksum is never installed.
- **Progress** arrives as `CreationStage`: resolving, downloading with an optional percentage, finishing.
- **Cancel** uses the `operationID` that the sheet made. `cancelServerCreation` sets a flag that the download checks.
- **A template** fills the form in Swift. The core then copies its Java path, auto restart and auto backup settings by itself, because the form does not show them.

## Importing a folder

1. The user picks a folder. `beginServerImport` walks through it and returns an `ImportAnalysisInfo` with a token.
2. The sheet fills in the name, software, version and port that were found. A folder without a JAR is refused.
3. `createServer` runs with the token, and the core copies the folder instead of downloading a JAR.

- **The path stays in the core.** Swift only holds the token, which lasts 30 minutes. At most 16 folders can wait, and the oldest is dropped first.
- **Software** comes from the JAR's name (`SOFTWARE_PATTERNS`). `neoforge` is checked before `forge`, because the longer name contains the shorter one.
- **The version** is the first complete Minecraft version in the JAR's name, then in `server.properties`. Both forms count: `1.21.4` and the newer `26.1`.
- **The JAR keeps its name.** The profile records it as `launchJar`, and the start uses it. A version change installs a new JAR and clears the record.
- **The copy goes to a hidden folder next to the target** and is swapped in at the end, so a failed copy never looks like a server.
- **Links are refused** in the analysis, so a copy cannot leave the picked folder.
- **After a failure the token is given back**, and the user can try again without picking the folder. After a cancel it is gone.

## Cloning, templates and deleting

- **Clone** copies the whole folder under a new ID and names it "`<name>` Copy". The server must be stopped.
- **Save as template** stores settings only, no files. `template_from_server` lists the copied fields.
- **Delete** first renames the folder to `.<id>.deleting-<uuid>`, then removes the server from the registry, then deletes the folder. If the registry fails, the folder gets its name back.
- **Clone and delete check the registered path.** The path in the registry must be the managed folder, otherwise nothing is touched.

## Starting

```mermaid
sequenceDiagram
    participant UI as Views
    participant RT as ServerRuntime
    participant C as CoreClient
    participant SM as ServerManager (Rust)
    participant J as Java process

    UI->>RT: start(serverID)
    RT->>C: serverEulaStatus
    alt EULA not accepted
        RT-->>UI: pendingEula opens the sheet
        UI->>RT: resumeAfterEula()
    end
    RT->>RT: status = starting
    RT->>C: resolveJava
    alt No suitable Java
        RT-->>UI: pendingJava asks: download, system Java or cancel
    end
    RT->>C: startServer
    C->>SM: start_registered_server
    SM->>SM: Check folder, memory, JVM arguments, JAR, EULA, Java
    SM->>J: java -Xmx -Xms … -jar server.jar nogui
    SM-->>RT: status online
    J-->>RT: console lines and metrics
```

- **The command** is `java -Xmx<n>M -Xms<n>M <JVM arguments> -jar <jar> nogui`, run in the server's folder. `launch_jar.rs` picks the JAR: the recorded one of an imported server, then `forge-server.jar` for Forge or `server.jar`, then a server JAR found in the folder.
- **EULA**: the core checks `eula.txt` twice, the second time right before the process starts. Swift's own check only decides whether to open the sheet.
- **Java**: only servers on Automatic can be missing one. An explicit choice skips the question, and [JAVA.md](JAVA.md) explains how Automatic picks.
- **Allowed Java executables** are `java` from `PATH`, the ones MC-Vector installed, and those in known system folders. Links are refused.
- **Allowed JVM arguments** are `-D…`, `-XX:+…`, `-XX:-…` and a list of G1 settings, at most 32. Arguments that load code or run commands, such as `-javaagent` and `-XX:OnError`, are refused.

## Stopping, restarting and quitting

- **Stop** sends `stop` to the server and waits 20 seconds. After that the process is killed.
- **Typing `stop` in the console** counts as a wanted stop too, so it causes no crash message and no automatic restart.
- **Restart** checks the profile and the EULA first, then stops and starts under one lock. If the start fails after that, the server stays stopped.
- **Quit** asks while any server is starting, running or stopping. `shutdownAllServers` then ends automatic backups, all servers and the ngrok tunnel, in that order.
- **Both editions use the same times**, from `shutdown.rs`.

## Status

`ServerRuntime.status(of:)` returns the temporary status if there is one, then the live one, then `offline`.

| Status | Set by | Can start | Color |
|---|---|---|---|
| `offline` | Core: the process ended normally | Yes | Gray |
| `starting`, `stopping`, `restarting` | Swift, while the action runs | No | Orange |
| `online` | Core: the process was started | No | Green |
| `crashed` | Core: the process ended with an error | Yes | Red |

- `online` means that the process exists. Minecraft may still be loading the world.
- `expected` on a status change is true when the user asked for the stop. A crash that was not expected shows a toast, and a notification if the server's setting allows it.
- **Automatic restart** is a server setting. `CrashRestarts` counts the attempts, and `ServerRuntime` waits the set delay before each. After the last attempt the server stays stopped. A server that ran for 60 seconds starts a new count.
- A server that had to be killed also ends as `crashed`, but without the toast, because its stop was expected.

## Console

- **Two streams, one list.** Standard output and standard error arrive together, and each `ConsoleLine` has `isStderr`. Java's own errors only appear on standard error.
- **The level** is found in the text: `FATAL`, then `ERROR` or `SEVERE`, then `WARN`, otherwise `INFO`.
- **Lines are sent every 50 ms, at most 200 at a time.** When a server writes faster than the buffer allows, the console says how many lines were skipped.
- **Answers to MC-Vector's own `tps` command** are used for the chart and kept out of the console.
- **Search** ignores case and can use regular expressions. Up to five lines can be pinned.
- **Following** ends only when the user scrolls up. A burst of lines also moves the end out of view, so the distance alone says nothing.
- **A command that fails stays in the field**, so it can be corrected and sent again.
- **The address** switches every 3 seconds between `localhost` and the public one while an ngrok tunnel is connected. See [NETWORK.md](NETWORK.md).

## Dashboard and metrics

| Value | Source | Interval |
|---|---|---|
| CPU and memory | The Java process, through `sysinfo` | 2 seconds |
| TPS | The answer to the `tps` command, on Paper and LeafMC only | 5 seconds |

- `MetricHistory` keeps the last 60 seconds in memory. Nothing is saved, and the charts are empty after a stop.
- Each snapshot has a `generation` (one per process start) and a `sequence`. `ServerRuntime` drops a snapshot of the same generation that is not newer than the one shown.
- CPU is limited to 0 to 100 % and TPS to 0 to 25 in the charts.
- The high CPU notification uses the server's threshold, 90 % by default, and comes at most once every 5 minutes per server. It compares the unlimited value, which can exceed 100 % on several cores.

## Storage

Paths are relative to the data folder that both editions share. [STRUCTURE.md](STRUCTURE.md) says where it is.

| Path | Content |
|---|---|
| `server-registry.sqlite3` | Servers (`server_registry_entries`) and templates (`server_template_entries`), one JSON text per row |
| `servers/<uuid>/` | The server itself: JAR, `server.properties`, worlds, plugins |
| `servers/<uuid>/eula.txt` | `eula=true` after the user accepts |
| `servers/.<uuid>.import-<uuid>` | A running import |
| `servers/.<uuid>.deleting-<uuid>` | A running deletion |

The command history is the only part in the app's own settings (`UserDefaults`): `console-history:<serverID>`, at most 100 commands per server. Console lines are not saved.

Fields of a server that this version does not know are kept in `extra` and written back. That way, one edition does not delete what the other one added.

## Limits

| What | Value | Constant |
|---|---|---|
| Servers running at once | 8 | `MAX_RUNNING_SERVERS` |
| Memory of a running server | 256 MB to 64 GB | `MIN_MEMORY_MB`, `MAX_MEMORY_MB` |
| Memory in the create form | 1 GB to 64 GB | `MAX_MEMORY_GB` |
| Time to stop before the kill | 20 seconds | `SERVER_STOP_GRACE_PERIOD` |
| Console lines kept per server | 2,000 | `ServerRuntime.maxLines` |
| Time between two commands | 100 ms | `COMMAND_MIN_INTERVAL` |
| Length of a command | 1,024 bytes, one line | `send_command` |
| Server JAR download | 512 MB | `MAX_JAR_BYTES` |
| Import | 100,000 files, 8 GB, 2 GB per file, 32 levels, 5 minutes | `external_copy.rs` |

## Rules to keep

- **Set `starting` before the Java check.** That check waits, and a second click in the meantime would start the server twice.
- **Pass the `PendingJava` value to the alert's buttons.** The alert has already cleared `pendingJava` when a button's task runs.
- **Take the server's lock first, then the global Java lock.** The Java lock is held until the process is registered, so that its Java cannot be removed or replaced during the start.
- **Mark an expected stop while holding the server map.** Otherwise the process could end before the mark exists, and a normal stop would look like a crash.
- **Send the old process's `offline` before the restart's `online`.** The exit signal is sent last for this reason.
- **Compare the `generation` before using anything from a process.** Late output of the old process must not reach the new one.
- **Observers must not block or fail.** They are called from background threads, and `RuntimeObserver` moves each event to the main queue in order.
- **Return a code, not only a message.** `run_error` turns the messages of the process manager into codes by their wording. After changing a message in `server_process.rs`, check that function.

## Tests

| What | Where |
|---|---|
| Status, EULA and Java questions, quitting | `native/Tests/MCVectorTests/Runtime/` |
| Create and import forms | `native/Tests/MCVectorTests/AddServer/` |
| Search, pins, history, following | `native/Tests/MCVectorTests/Console/` |
| Charts and number formats | `native/Tests/MCVectorTests/Dashboard/` |
| The core | `#[cfg(test)]` at the end of each Rust module |

Run one group with `native/test.sh --swift-only --filter ServerRuntimeTests`, or one Rust module with `cargo test -p mcvector-core server_process`. A debug build can start a stand-in instead of Java, which [CAPTURES.md](CAPTURES.md) describes.

Related: [SERVER_SETTINGS.md](SERVER_SETTINGS.md), [JAVA.md](JAVA.md), [BACKUPS.md](BACKUPS.md), [NETWORK.md](NETWORK.md), [CORE.md](CORE.md).
