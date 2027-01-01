# Backups

How MC-Vector backs up a server, restores it, and makes automatic backups. [All documents](README.md)

A backup is a ZIP file of the whole server folder. The Swift code is in `native/Sources/MCVector/Backups/`, and the core does the work in `crates/mcvector-core/src/backups/`.

- [Entry points](#entry-points)
- [Who does what](#who-does-what)
- [Creating a backup](#creating-a-backup)
- [Restoring](#restoring)
- [Automatic backups](#automatic-backups)
- [Deleting old backups](#deleting-old-backups)
- [Storage](#storage)
- [Limits](#limits)
- [Rules to keep](#rules-to-keep)
- [Tests](#tests)

## Entry points

| Action | Where |
|---|---|
| Create a backup | Backups view, AI assistant, the wizard that changes a server's version |
| Restore | Buttons and context menu in the Backups view, AI assistant |
| Delete, edit tags | Buttons and context menu in the Backups view |
| Show in Finder, copy name or path | Context menu in the Backups view |
| Set up automatic backups | Automation page of the server settings |

## Who does what

### Swift

The files are under `native/Sources/MCVector/` unless the table says otherwise.

| Type | File | Role |
|---|---|---|
| `BackupsModel` | `Backups/BackupsModel.swift` | The list, its sorting, the running action and its progress. |
| `BackupsView` | `Backups/BackupsView.swift` | The view, as cards or as a table (`BackupsLayout`). |
| `CreateBackupSheet` | `Backups/BackupSheets.swift` | Name, compression and the estimated time. |
| `BackupTagsSheet` | `Backups/BackupSheets.swift` | Tags and a note. |
| `AutoBackupScheduler` | `Backups/AutoBackupScheduler.swift` | Asks the core every minute whether a backup is due, and shows the result. |
| `CoreClient` | `native/Sources/MCVectorCore/CoreClient+Backups.swift` | The backup functions of the core, with progress and cancel. |

### Rust

The modules are under `crates/mcvector-core/src/backups/`.

| Module | Role |
|---|---|
| `engine.rs` | Writes, reads and checks archives. |
| `create.rs`, `restore.rs`, `delete.rs` | One action each. |
| `catalog.rs` | Lists backups and deletes old ones. |
| `tags.rs` | Tags and notes. |
| `estimate.rs` | Estimates the duration from the last 5 backups. |
| `auto.rs` | Schedules and runs automatic backups. |

## Creating a backup

```mermaid
sequenceDiagram
    participant U as User
    participant M as BackupsModel
    participant C as Rust core
    participant S as Server

    U->>M: Create
    M->>C: createBackup
    alt the server runs
        C-->>M: confirmationRequired
        M->>U: Stop the server for this?
        M->>C: createBackup, stopRunningServer
        C->>S: stop and wait
    end
    C->>C: write the ZIP and its manifest
    C->>S: start again, if it ran before
    C-->>M: created, with the new entry
```

- **The server stands still during a backup.** Files that change while they are copied would not fit together. The core starts the server again afterwards, also when the backup failed or was cancelled.
- **A failed restart does not make the backup fail.** It is reported as its own warning.
- **The name** defaults to "Backup", the server's name and the time. An existing file is never replaced.
- **Everything in the folder is included** except `session.lock`, which belongs to a running server.
- **Each archive carries a manifest** with server, time and, per file, size and SHA-256.
- **The archive gets its name last.** It is written under a hidden name first, so an aborted backup never appears in the list.
- **Cancel** works at any time and leaves nothing behind.
- **The new backup is added to the list directly.** Reading the list again would hash every archive first.

## Restoring

1. The app asks for confirmation, because the current server folder is replaced.
2. The core refuses a running server.
3. It unpacks the archive into a folder next to the server and compares every file with the manifest.
4. It moves the current folder aside and the new one in. If that fails, the old folder comes back.

- **The folder is exactly as it was.** Files that are not in the backup are gone afterwards.
- **An archive without a valid manifest, or from another server, is refused.**
- **Restoring cannot be cancelled.**
- **The registry stays as it is.** The settings of the server in MC-Vector, such as its memory, are not part of a backup.

## Automatic backups

`AutoBackupScheduler` calls `tickAutomaticBackups` every 60 seconds while the app is open. The core decides which servers are due.

- **Only running servers are backed up.** A server that is off gets its backup soon after it runs again.
- **The server is stopped and started again** in the same way as for a backup by hand.
- **The interval starts when it is switched on**, so the first backup comes after one full interval.
- **Daily and weekly** backups use the local time of the Mac.
- **Schedules are kept in memory.** Changing the settings or opening the app starts them anew.
- **After an error** the next attempt comes a minute later.
- **The result** appears as a message, and as a notification while the app is in the background.

The settings and their limits are in [SERVER_SETTINGS.md](SERVER_SETTINGS.md).

## Deleting old backups

After each automatic backup, `apply_retention` deletes backups above the number or the age that the user set. 0 means no limit.

- **Backups made by hand are never deleted by this.** The manifest records how a backup was made.
- **A failure here is only a warning.** The new backup stays valid.

## Storage

Paths are relative to the data folder.

| Path | Content |
|---|---|
| `backups/<server id>/*.zip` | The archives |
| `backups/<server id>/.mc-vector-backup-catalog.json` | The list, rebuilt from the archives |
| `backups/<server id>/.mc-vector-backup-meta.json` | Tags and notes, shared with the Tauri edition |

The layout of the view, cards or table, is saved in `UserDefaults` under `backups.layout`.

## Limits

| What | Value | Constant |
|---|---|---|
| Files in a backup | 100,000 | `ARCHIVE_POLICY` in `engine.rs` |
| Size of the ZIP | 2 GB | `ARCHIVE_POLICY` in `engine.rs` |
| Unpacked size | 8 GB, 2 GB per file | `ARCHIVE_POLICY` in `engine.rs` |
| Server name in the file name | 120 bytes | `MAX_SERVER_NAME_IN_BACKUP_BYTES` |
| Time between two checks | 60 seconds | `AutoBackupScheduler.start` |

## Rules to keep

- **Stop the server inside the same operation.** The lock is held from the stop to the restart, so nobody can start the server in between.
- **Never trust an archive.** Names, sizes, links and the compression ratio are checked again on every read.
- **Keep unknown fields of the metadata file.** The Tauri edition writes to it too.
- **Report the archive and its catalog separately.** A backup whose catalog could not be saved is still a good backup.
- **Show progress as real work.** The core sends 1.0 only after the files are in place.

## Tests

| What | Where |
|---|---|
| List, sheets, menus and scheduler messages | `native/Tests/MCVectorTests/Backups/` |
| Creating and restoring through the bridge | `native/Tests/MCVectorCoreTests/` |
| Archives, limits, retention and schedules | the modules in `crates/mcvector-core/src/backups/` |

Run them with `native/test.sh --swift-only --filter Backup` or `cargo test -p mcvector-core backups`.

Related: [SERVERS.md](SERVERS.md), [SERVER_SETTINGS.md](SERVER_SETTINGS.md), [CORE.md](CORE.md).
