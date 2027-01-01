# Rust core

The rules that every part of the shared Rust core follows: errors, paths, file writes, downloads, locks and secrets. [All documents](README.md)

The core is `crates/mcvector-core`, a library without any interface. The Native app reaches it through `crates/mcvector-ffi`, the Tauri edition through `src-tauri/src/commands/`. What the core does for each feature is in that feature's document. This one is about what they have in common.

- [Who does what](#who-does-what)
- [Errors](#errors)
- [Staying in the data folder](#staying-in-the-data-folder)
- [Writing files](#writing-files)
- [Downloads](#downloads)
- [One operation at a time](#one-operation-at-a-time)
- [Progress and cancelling](#progress-and-cancelling)
- [Secrets](#secrets)
- [Shared settings](#shared-settings)
- [Limits](#limits)
- [Rules to keep](#rules-to-keep)
- [Adding a function](#adding-a-function)
- [Error codes](#error-codes)
- [Tests](#tests)

## Who does what

### Rust

The modules are under `crates/mcvector-core/src/`.

| Module | Role |
|---|---|
| `error.rs` | `CoreError` and the list of its codes. |
| `paths.rs` | The data folder of release and debug builds. |
| `managed_path.rs` | Turns a server ID and a relative path into a safe path. |
| `managed_files.rs` | Lists, reads, writes, moves and deletes files below a managed folder. |
| `external_copy.rs` | Copies files from outside into a managed folder, within limits. |
| `download.rs` | Downloads over HTTPS with a checksum. |
| `operations.rs` | The locks of servers, Java and ngrok. |
| `secret_store.rs` | The system's credential store. |
| `config.rs` | Reads and changes the shared `config.json`. |
| `instance_lock.rs` | Keeps the second edition out. See [APP_LIFECYCLE.md](APP_LIFECYCLE.md#one-edition-at-a-time). |
| `recovery_record.rs` | The stages of an operation that a crash may interrupt. |

`crates/mcvector-ffi/src/lib.rs` holds the session (lock, registry, managers) and converts records and errors for Swift. `jar_upgrade.rs`, `java_runtimes.rs`, `ngrok.rs`, `plugins.rs` and `proxy_network.rs` next to it do the same for their features.

### Swift

| Type | File | Role |
|---|---|---|
| `CoreClient` | `native/Sources/MCVectorCore/CoreClient.swift` and its `CoreClient+….swift` files | Typed functions for the app. |
| `CoreError` | `native/Sources/MCVectorCore/CoreError.swift` | Code, message, `retryable` and the translated text. |

## Errors

Every failure is a `CoreError` with three parts:

| Part | Use |
|---|---|
| `code` | Stable, `<domain>.<reason>`. The code decides what the app does and which text it shows. |
| `message` | Plain English with details, for logs and as a fallback. |
| `retryable` | Whether trying again without a change can work. |

- **The text comes from the code.** Swift looks up `error.<code>`, for example `error.server.running`, and falls back to `error.unknown`.
- **Messages hold no secrets, no absolute paths and no backtraces**, because they can end up in front of the user. The FFI crate also replaces the data folder in messages with `<data>`.
- **A cancelled operation is an error too**, `operation.cancelled`. Views check for it and stay quiet.
- **Worth a retry by default** are network failures, a held lock, a running server, an expired plan or session, and a full list of running servers. `default_retryable` has the exact list, and a module can set another value for one error.

The full list is at [Error codes](#error-codes).

## Staying in the data folder

No caller passes an absolute path to change something. It names one of four managed folders, the server and a relative path.

```mermaid
flowchart TD
    R["ManagedPathRequest<br/>root, server ID, relative path"] --> I{"Server ID valid?"}
    I -- no --> X[Refused]
    I -- yes --> A{"Relative, without .. ?"}
    A -- no --> X
    A -- yes --> W["Walk the real folders,<br/>one part at a time"]
    W --> L{A link on the way?}
    L -- yes --> X
    L -- no --> P[Resolved path]
```

| Managed folder | In the data folder |
|---|---|
| `Servers` | `servers/<server ID>/` |
| `Backups` | `backups/<server ID>/` |
| `Java` | `java/` |
| `Ngrok` | `ngrok/` |

- **Links are refused everywhere**, also reparse points on Windows. Otherwise a link inside a server could lead a write or a delete out of its folder.
- **Only the last part of a path may be missing**, so that a new file can be created there.
- **The registered path of a server must be its managed folder.** If it is not, the operation fails with `server.unmanaged` or `server_settings.unmanaged`.

## Writing files

- **`atomic_write` writes a temporary file next to the target** and swaps it in. The old file stays until the new one is complete.
- **Nothing is replaced by accident.** `create_file` and `move_entry` fail when the target exists.
- **Text keeps its form.** `TextDocument` remembers the byte order mark and the line endings. A file that mixes line endings gets the more frequent one, and LF when both are equal.
- **Files from outside are copied into a hidden folder first** and moved into place when everything has arrived.

## Downloads

```mermaid
sequenceDiagram
    participant C as Caller
    participant D as download.rs
    participant S as Server

    C->>D: URL, allowed hosts, checksum, size limit
    D->>D: HTTPS, host allowed, no user, port or fragment?
    D->>S: request
    S-->>D: redirect
    D->>D: check the new address the same way
    S-->>D: bytes
    D->>D: write a temporary file, count and hash
    D->>D: size and checksum right?
    D->>C: the file under its final name
```

- **Only HTTPS and only known hosts.** Each feature has its own list. An IP address instead of a name is refused.
- **A JAR or program without a checksum is not installed.** Plugins are the one exception, and only after the user allowed it in Settings. See [PLUGINS.md](PLUGINS.md).
- **SHA-256 is the normal checksum.** SHA-1 is only used to compare with the values that Mojang and Modrinth publish.
- **A failed transfer is tried a second time.** A cancelled one and one that broke a rule are not.

## One operation at a time

`ServerOperationManager` hands out a guard for a server or for a shared resource. The guard is released when it goes out of scope.

- **One lock per server.** Start, stop, restart, backup, restore, file changes and installs of the same server wait for each other.
- **Two global locks**, `JavaRuntime` and `NgrokRuntime`, protect what several servers share.
- **Several servers at once** are locked in a sorted order with `acquire_many`, so two operations cannot wait for each other forever.
- **`OperationKind` names the operation** for logs and messages. It does not change who waits.

## Progress and cancelling

- **Long operations get an ID from the caller.** The same ID cancels them.
- **Cancelling sets a flag** that the operation checks at safe points. A true answer means that the request arrived, not that the work has ended.
- **Once the swap into place has started, an operation is finished**, not cancelled.
- **In Swift a long operation returns a handle** with `progress`, an `AsyncStream` that keeps only the newest event, and `value()` for the result. Dropping the stream does not stop the work.

## Secrets

The ngrok token is the only secret. It is kept in the Keychain on macOS, in the Credential Manager on Windows and in the Secret Service on Linux.

- **The value never appears** in errors, logs, events or `config.json`. The app can only ask for a `TokenStatus`: missing, present or access denied.
- **A saved value is read back** to make sure that the store really kept it.
- **Both editions use the same entry**, service `com.mcvector.desktop` and key `ngrok-auth-token`. Debug builds add their identifier to the service name.
- **Automated runs keep it in memory.** With `MC_VECTOR_E2E=1`, a debug build never touches the Keychain.

## Shared settings

`config.json` in the data folder belongs to both editions.

| Key | Values | Default |
|---|---|---|
| `locale` | `en`, `ja` | The system language |
| `updateChannel` | `stable`, `beta` | `stable` |
| `allowUnverifiedPluginDownloads` | true, false | false |
| `javaVersions` | The registered Java runtimes, see [JAVA.md](JAVA.md) | None |

`set_value` changes one key and keeps all others, also those that this version does not know. A file that cannot be parsed is never overwritten.

## Limits

| What | Value | Constant |
|---|---|---|
| Text file to read or write | 16 MB | `MAX_TEXT_BYTES` |
| Copy from outside | 100,000 files, 8 GB, 2 GB per file, 32 levels, 5 minutes | `MAX_IMPORT_…` in `external_copy.rs` |
| Items per import into a server | 1,024 | `MAX_IMPORT_TOP_LEVEL_ENTRIES` |
| Time to measure a folder | 3 seconds, then the size counts as a minimum | `DIRECTORY_SIZE_BUDGET` |
| Redirects of a download | 5 | `MAX_REDIRECTS` |
| Attempts of a download | 2 | `MAX_ATTEMPTS` |
| Length of a secret | 4,096 characters | `MAX_CREDENTIAL_CHARS` |
| Length of a server ID | 128 | `validate_server_id` |

## Rules to keep

- **Return a code for every failure the user can act on.** `internal.unknown` tells them nothing.
- **Add a new code to the enum and to `CoreErrorCode::ALL`**, and add `error.<code>` to the strings in both languages. A test checks that `CoreErrorCode::ALL` is complete.
- **Resolve every path with `resolve_managed_request`.** Joining strings would skip the check for links.
- **Take a server's lock before you read what you are going to change.** Otherwise another operation can change it in between.
- **Take a server's lock first and a global lock second**, as starting a server does. The other order could block both.
- **Do blocking work outside the async threads**, with `spawn_blocking`. Hashing a backup takes seconds.
- **Test limits and failures against a local server.** Tests never reach the internet.

## Adding a function

1. Write it in `mcvector-core` with its tests. It gets the data folder and the managers it needs as arguments.
2. Export it in `crates/mcvector-ffi` with `#[uniffi::export]`. Convert JSON values to typed fields here, so that Swift never sees raw JSON.
3. Run `native/build.sh`, which renews the bindings. Commit them together with the Rust change.
4. Add a typed function to `CoreClient` that throws `CoreError`.
5. When the Tauri edition needs it too, add a command in `src-tauri/src/commands/` and a wrapper in `src/lib/`.

## Error codes

<!-- generated:core-error-codes -->
| Code | Meaning |
|---|---|
| `lock.held_by_other` | Another MC-Vector instance holds the lock. Retryable once that app quits. |
| `lock.unavailable` | The lock file could not be opened or locked (for example, permissions). |
| `path.app_data_unavailable` | The platform application-data directory could not be resolved. |
| `operation.cancelled` | The operation was cancelled by the caller. |
| `internal.unknown` | An unexpected failure with no more specific code. |
| `core.not_started` | Data was requested before the core took the instance lock and opened the registry. |
| `registry.open_failed` | The server registry database could not be opened or migrated. |
| `registry.read_failed` | The server registry could not be read. |
| `server.running` | The operation needs the server to be stopped. |
| `server.operation_failed` | A server management operation (clone, delete, template) failed. |
| `config.write_failed` | The shared config.json could not be read or written. |
| `server.invalid_name` | The server name is empty, too long, or uses unsupported characters. |
| `server.invalid_port` | The server port is outside 1–65535. |
| `server.invalid_memory` | The server memory is outside 1–64 GB. |
| `server.invalid_request` | Another server setting (software, version, schedule…) is invalid. |
| `download.network_failed` | A download or provider request failed on the network. |
| `download.checksum_mismatch` | Downloaded bytes did not match the provider's checksum or size. |
| `download.too_large` | A download is larger than the allowed size. |
| `download.unavailable` | The provider's download information could not be read. |
| `import.too_large` | The folder to import has too many files, is too large, or is nested too deeply. |
| `import.invalid_folder` | The folder to import is not a real folder, contains links, or changed while importing. |
| `import.timed_out` | Importing the folder took longer than the time limit. |
| `import.session_expired` | The picked folder is no longer available; pick it again. |
| `server.eula_required` | The Minecraft EULA must be accepted before the server starts. |
| `server.java_invalid` | The configured Java executable cannot be used. |
| `server.limit_reached` | Too many servers are running at once. |
| `server.not_running` | The server is not running. |
| `server.command_rejected` | The console command is empty, too long, multi-line, or sent too quickly. |
| `files.already_exists` | An item with the same name already exists. |
| `files.too_large` | The file is too large to open or save. |
| `files.not_text` | The file is not UTF-8 text. |
| `files.invalid_name` | The name is empty or uses unsupported characters. |
| `server.not_found` | A registered server profile could not be found. |
| `server.unmanaged` | A server's stored path does not point to its managed directory. |
| `properties.missing` | The server.properties file does not exist. |
| `properties.malformed` | The server.properties file contains malformed entries. |
| `properties.invalid` | A server.properties key or value is invalid. |
| `properties.io` | The server.properties file could not be read or written. |
| `player.invalid_name` | A player name is invalid. |
| `player.invalid_ip` | A banned IP address is invalid. |
| `player.invalid_file` | A player list path is not a regular file. |
| `player.list_too_large` | A player list file exceeds the supported size. |
| `player.malformed_list` | A player list file contains malformed JSON. |
| `player.io` | A player list file could not be read or written. |
| `server_settings.not_found` | A requested server settings profile could not be found. |
| `server_settings.unmanaged` | The registered server settings path is outside the managed server root. |
| `server_settings.invalid_name` | The server settings name is invalid. |
| `server_settings.invalid_port` | The server settings port is outside 1–65535. |
| `server_settings.invalid_memory` | The server settings memory is outside the supported range. |
| `server_settings.invalid_request` | A server settings field is invalid. |
| `server_settings.io` | Server settings files could not be read or written. |
| `server_settings.registry` | The server registry could not be updated with server settings. |
| `backup.invalid_name` | The requested backup name is invalid. |
| `backup.not_found` | The requested backup does not exist in the managed backup catalog. |
| `backup.corrupt_archive` | The backup archive is corrupt or fails integrity validation. |
| `backup.catalog_failed` | The backup catalog could not be read or written. |
| `backup.restore_failed` | A backup could not be restored safely. |
| `backup.invalid_source` | A backup source is invalid or has no files to archive. |
| `backup.io` | A backup filesystem operation failed. |
| `plugin.catalog_failed` | Catalog or project metadata could not be loaded. |
| `plugin.invalid_request` | The plugin operation has invalid input. |
| `plugin.install_failed` | The installer could not complete the requested transaction. |
| `plugin.session_expired` | The caller needs to prepare a fresh install plan. |
| `plugin.io` | Installed files or origin metadata could not be read or written. |
| `plugin.incompatible` | The plugin is incompatible with the server profile. |
| `plugin.unverified_blocked` | A checksum is missing and unverified downloads are disabled. |
| `plugin.source_rejected` | The provider or download source failed validation. |
| `plugin.destination_rejected` | The installation destination failed validation. |
| `java.invalid_request` | A Java major version or path is malformed. |
| `java.in_use` | A running server uses the Java runtime; stop it first. |
| `java.duplicate` | A runtime for the same major version is already installed by MC-Vector. |
| `java.unsupported_platform` | No Java download exists for this operating system or CPU. |
| `java.invalid_executable` | The picked file is not an acceptable java executable. |
| `java.probe_failed` | The runtime did not report its version. |
| `java.archive_invalid` | The Java archive is unsafe or malformed. |
| `java.registry_invalid` | The saved Java runtime list is malformed; it was left untouched. |
| `java.install_failed` | Installing or removing a Java runtime failed on disk. |
| `server_jar.unsupported` | The server software cannot be upgraded automatically. |
| `server_jar.not_available` | The provider has no downloadable build for the requested version. |
| `server_jar.unverified` | The provider publishes no checksum, so the jar is not installed. |
| `server_jar.plan_expired` | The upgrade plan expired or was already used; prepare it again. |
| `server_jar.profile_changed` | The server's software or version changed after the plan was made. |
| `server_jar.install_failed` | The new server jar could not be installed; the previous jar was kept. |
| `server_jar.invalid_request` | The requested upgrade target is invalid (for example, not newer). |
| `server.version_locked` | Server software and version can only be changed through the JAR workflow. |
| `proxy.invalid_request` | The proxy network request is invalid. |
| `proxy.invalid_port` | The proxy port must be between 1 and 65535. |
| `proxy.port_exhausted` | There are not enough backend ports available for the requested servers. |
| `proxy.backend_is_proxy` | A proxy server cannot be configured as a backend. |
| `ngrok.invalid_request` | The ngrok tunnel request is invalid (protocol, port or server). |
| `ngrok.token_missing` | No ngrok auth token is saved; add one first. |
| `ngrok.token_invalid` | The ngrok auth token is blank, too long, or contains control characters. |
| `ngrok.token_access_denied` | The credential store refused access to the ngrok token (denied or locked). |
| `ngrok.token_store_failed` | The ngrok token could not be saved to or read from the credential store. |
| `ngrok.not_installed` | The ngrok binary is not installed yet. |
| `ngrok.binary_invalid` | The ngrok binary in the managed folder is a link, not a file, or not executable. |
| `ngrok.not_running` | No ngrok tunnel is running. |
| `ngrok.start_failed` | The ngrok process could not be started. |
| `ngrok.stop_failed` | The running ngrok process did not stop in time; the tunnel may still be up. |
| `ngrok.shutting_down` | The app is quitting, so no new ngrok tunnel is started. |
| `ngrok.download_rejected` | The ngrok download URL or host is not an approved HTTPS source. |
| `ngrok.archive_invalid` | The ngrok archive is unsafe, malformed, or exceeds its limits. |
| `ngrok.install_failed` | The ngrok binary could not be staged or installed; the previous binary was kept. |
| `plugin.version_not_found` | A provider version selected for a plugin is no longer available. |
<!-- /generated -->

## Tests

| What | Where |
|---|---|
| Each module | `#[cfg(test)]` at its end, or a `tests.rs` next to it |
| The FFI crate, including the session | `crates/mcvector-ffi/src/` |
| The Swift side with the real core | `native/Tests/MCVectorCoreTests/` |
| A local HTTP server for download tests | `crates/mcvector-core/src/test_http.rs` |

Run them with `cargo test -p mcvector-core -p mcvector-ffi`, or together with the Swift tests in `native/test.sh`.

Related: [STRUCTURE.md](STRUCTURE.md), [BUILD.md](BUILD.md), [TESTING.md](TESTING.md), [SERVERS.md](SERVERS.md).
