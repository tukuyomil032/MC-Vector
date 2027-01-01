# Players

How MC-Vector edits the allowlist, the operators and the bans of a server. [All documents](README.md)

The Users view is in `native/Sources/MCVector/Users/`. The core reads and writes the four files in `crates/mcvector-core/src/players.rs`.

- [Entry points](#entry-points)
- [Who does what](#who-does-what)
- [The four lists](#the-four-lists)
- [Adding and removing](#adding-and-removing)
- [Names and UUIDs](#names-and-uuids)
- [Limits](#limits)
- [Rules to keep](#rules-to-keep)
- [Tests](#tests)

## Entry points

| Action | Where |
|---|---|
| Add or remove an entry | Users view, AI assistant |
| See who is online | Dashboard, see [SERVERS.md](SERVERS.md) |
| Turn the allowlist on | `white-list` in the settings of the server, see [SERVER_SETTINGS.md](SERVER_SETTINGS.md) |

## Who does what

| Type | File | Role |
|---|---|---|
| `UsersModel` | `native/Sources/MCVector/Users/UsersModel.swift` | Loads the lists, adds and removes entries, sends the command. |
| `UsersView`, `UserRow`, `UserAvatar` | `native/Sources/MCVector/Users/UsersView.swift` | Four cards with rows, a count and a field. |
| `PlayerListCommand` | `native/Sources/MCVectorCore/PlayerListCommand.swift` | The console command for a change. |
| `get_player_lists`, `mutate_player_list` | `crates/mcvector-core/src/players.rs` | Reads and changes the files. |

## The four lists

| List | File | Command to add | Command to remove |
|---|---|---|---|
| Allowlist | `whitelist.json` | `whitelist add` | `whitelist remove` |
| Operators | `ops.json` | `op` | `deop` |
| Banned players | `banned-players.json` | `ban` | `pardon` |
| Banned IP addresses | `banned-ips.json` | `ban-ip` | `pardon-ip` |

The files are in the server folder and have Minecraft's own format. A missing file is an empty list. New operators get level 4. New bans have no end and the reason "Banned by Admin" or "IP Banned".

## Adding and removing

```mermaid
sequenceDiagram
    participant U as User
    participant M as UsersModel
    participant C as Rust core
    participant S as Server

    U->>M: name or address
    M->>C: mutatePlayerList
    C->>C: check, look up the name, write the file
    C-->>M: new lists and the exact name
    opt the server runs
        M->>S: console command
        M->>C: read the lists again after half a second
    end
```

- **The file is always written first.** A running server does not notice that, so it also gets the command.
- **If the command fails**, the change is saved and a warning says that the running server did not take it over.
- **The lists are read again afterwards**, because the server writes its own dates and levels.
- **An entry that is already there** is not added twice. The case of the letters does not matter.
- **Removing asks for confirmation.**
- **A rejected name or address** is explained below the field.

## Names and UUIDs

- **The core asks Mojang for the player** and saves the name as Mojang writes it, together with the UUID.
- **If Mojang does not know the name or cannot be reached**, the name is saved as it was typed, without a UUID. Minecraft decides about it at the next start.
- **Faces come from `minotar.net`.** If a face cannot be loaded, Steve's face or a symbol is shown.

## Limits

| What | Value | Constant |
|---|---|---|
| A list file | 4 MB | `MAX_PLAYER_LIST_BYTES` |
| Entries in a list | 100,000 | `MAX_PLAYER_LIST_ENTRIES` |
| Waiting for Mojang | 5 seconds | `MOJANG_TIMEOUT` |

## Rules to keep

- **Use the name that the core returns** for the command. It can differ from what the user typed.
- **Check all four files before writing one.** A damaged neighbour file would otherwise let the change succeed and the answer fail.
- **Look up the name before taking the server's lock**, so that a slow network does not block the server.
- **Keep a row's identity through a reload.** `UsersModel.rows` builds it from the name or address, because the server changes dates and levels.

## Tests

| What | Where |
|---|---|
| Model and view | `native/Tests/MCVectorTests/Users/` |
| Commands | `native/Tests/MCVectorCoreTests/PlayerListCommandTests.swift` |
| Files, limits and lookup | `crates/mcvector-core/src/players.rs` |

Run them with `native/test.sh --swift-only --filter Users` or `cargo test -p mcvector-core players`.

Related: [SERVERS.md](SERVERS.md), [SERVER_SETTINGS.md](SERVER_SETTINGS.md), [CORE.md](CORE.md).
