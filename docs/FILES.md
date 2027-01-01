# Files

How the Files view works: browsing a server's folder, what MC-Vector adds for Minecraft, and the NBT viewer. [All documents](README.md)

The view itself is [FilesKit](https://github.com/tukuyomil032/FilesKit), a Swift package of its own: the browser, its toolbar, the file operations, undo and the general icons. FilesKit knows nothing about servers. MC-Vector's part is in `native/Sources/MCVector/Files/`, and the file operations run in the Rust core.

- [Entry points](#entry-points)
- [Who does what](#who-does-what)
- [Opening a file](#opening-a-file)
- [Changing files](#changing-files)
- [Minecraft's facts](#minecrafts-facts)
- [The NBT viewer](#the-nbt-viewer)
- [Check Format](#check-format)
- [Limits](#limits)
- [Rules to keep](#rules-to-keep)
- [Tests](#tests)

## Entry points

| Action | Where |
|---|---|
| Browse, open, rename, move, compress, delete | Files view |
| Check Format | Files toolbar, for one JSON, YAML or `.properties` file |
| Start, stop, restart, server settings | » menu of the Files toolbar |
| The same operations by the assistant | See [ASSISTANT.md](ASSISTANT.md) |

## Who does what

### Swift

| Type | File | Role |
|---|---|---|
| `FilesHost` | `FilesHost.swift` | One server's state: FilesKit's `FilesModel`, the open file and the result of Check Format. |
| `FilesView` | `FilesView.swift` | Shows FilesKit's `FilesBrowser`, the editor or the NBT viewer. |
| `MCVectorFileSystem` | `MCVectorFileSystem.swift` | Connects FilesKit to the Rust core (`ArchivingFileSystem`). |
| `FilesServerActions` | `FilesServerActions.swift` | The server's buttons in the » menu. |
| `MinecraftFacts` | `MinecraftFacts.swift` | What is known about a world, region or NBT file. |
| `MinecraftIcons` | `Icons/MinecraftIcons.swift` | Icons and a file kind for Minecraft's files. |
| `FileKind` | `FileKind.swift` | Which files the editor refuses and which open in the NBT viewer. |
| `NbtTreeModel`, `NbtTreeView` | `NbtTreeModel.swift`, `NbtTreeView.swift` | The NBT viewer. |

### Rust

| Module | Role |
|---|---|
| `managed_files.rs` | Lists, creates, renames, moves, copies and deletes inside the managed folder. Reads and writes text. |
| `backups/` | Compresses and extracts archives, with the same code as for backups. |
| `external_copy.rs` | Copies files in from outside and limits their size and number. |
| `nbt_view.rs` | Reads NBT files, `level.dat` and region files. |

## Opening a file

```mermaid
flowchart TD
    open[Open a file] --> nbt{NBT file?}
    nbt -- yes --> tree[NBT viewer, read only]
    nbt -- no --> binary{Known binary or over 5 MiB?}
    binary -- yes --> refuse[The editor says why it cannot open it]
    binary -- no --> text{UTF-8 text?}
    text -- no --> refuse
    text -- yes --> editor[Editor]
```

The editor and the NBT viewer replace the browser until they are closed. See [EDITOR.md](EDITOR.md) for the editor.

## Changing files

- **Every operation runs in the core**, which checks that the path stays inside the server's folder. See [CORE.md](CORE.md).
- **Operations of one server wait for each other**, so a move cannot run during a backup.
- **Deleting moves files to the Trash.** FilesKit does this with the path from `localURL(_:)`, and can undo it.
- **Errors keep the app's own text.** `FilesError.init(_:)` turns the core's code into one that FilesKit knows and keeps the message in the app's language.
- **FilesKit does not watch the folder.** It lists a folder again after its own operations and when the editor closes. Other code that changes files calls `AppState.filesChanged(_:)`, and the open list is read again.

## Minecraft's facts

The information of a selected item shows what `MinecraftFacts` can read.

| Item | Shown |
|---|---|
| World folder (with `level.dat`) | Name, seed, version, game mode, hardcore, last played |
| Region file (`.mca`, `.mcr`) | Number of saved chunks |
| NBT file | Number of tags |

If a file cannot be read, these rows are left out.

## The NBT viewer

- **Opens** `.dat`, `.dat_old`, `.nbt`, `.schem`, `.schematic` and `.litematic`, compressed with gzip or zlib or not at all.
- **Shows** a tree with the name, type and value of each tag. The first two levels are open at first.
- **Explains known values:** dates for `LastPlayed`, names for `GameType`, yes or no for `hardcore` and `allowCommands`.
- **The search** looks in names and values and keeps the tags above each match.
- **Values and paths can be copied.** Files are never changed.

## Check Format

`FilesHost.checkFormat` looks at one file without opening it.

1. The core reads it as text.
2. JSON and YAML are parsed with tree-sitter. A syntax error ends the check with its line.
3. If a schema fits the file, the values are checked like in the editor.

The problems appear in a sheet. Choosing one opens the editor at its line.

## Limits

| What | Value | Constant |
|---|---|---|
| Text the core reads | 16 MiB | `MAX_TEXT_BYTES` |
| NBT data after unpacking | 64 MiB | `MAX_NBT_BYTES` |
| Tags in the NBT viewer | 20,000, then a note says that the rest is missing | `MAX_NBT_NODES` |
| Time to add up a folder's size | 3 seconds, then the size so far | `DIRECTORY_SIZE_BUDGET` |
| Items copied in at once | 1,024 | `MAX_IMPORT_TOP_LEVEL_ENTRIES` |
| One copied file, and all together | 2 GiB, 8 GiB | `MAX_IMPORT_SINGLE_FILE_BYTES`, `MAX_IMPORT_TOTAL_BYTES` |

## Rules to keep

- **What other apps could use belongs in FilesKit**, and what only Minecraft needs belongs here.
- **Keep the core and FilesKit's `LocalFileSystem` alike.** `MCVectorFileSystemTests` runs the same steps on both and compares the results, so change both together.
- **Switch between browser and editor with a fade only.** Moving the AppKit text view in an animation made the window lay itself out again and again.
- **Keep the id `validate`** of the Check Format button. It is saved in the user's toolbar layout.

To change FilesKit and the app together, see [BUILD.md](BUILD.md#local-packages).

## Tests

| What | Where |
|---|---|
| State, actions, facts, NBT tree | `native/Tests/MCVectorTests/Files/` |
| The core and FilesKit act alike | `native/Tests/MCVectorTests/Files/MCVectorFileSystemTests.swift` |
| File operations and NBT | `cargo test -p mcvector-core managed_files`, `cargo test -p mcvector-core nbt_view` |
| In the running app | `VERIFY-files`, see [CAPTURES.md](CAPTURES.md) |

Related: [EDITOR.md](EDITOR.md), [CORE.md](CORE.md), [BACKUPS.md](BACKUPS.md), [DESIGN.md](DESIGN.md).
