# GlassKit and FilesKit

The glass controls and the Files view are packages of their own. This page covers how the app uses them and how to change them together with the app.

## Working on GlassKit

The glass controls come from the [GlassKit](https://github.com/tukuyomil032/GlassKit) package; its [docs](https://github.com/tukuyomil032/GlassKit/tree/main/docs) have the guides and the API reference. To try changes to it in this app before they are released, point the build at your own checkout (run from the repository root):

```sh
swift package --package-path native --scratch-path native/.build/swift edit GlassKit --path /path/to/GlassKit
native/build.sh
```

`build.sh` now compiles that checkout. Both path options are needed: without them SwiftPM does not change the build that `build.sh` runs. While editing, `native/Packages/GlassKit` is a link to your checkout; git ignores it.

Go back to the released version with:

```sh
swift package --package-path native --scratch-path native/.build/swift unedit GlassKit
```

## FilesKit and the Files view

The Files view is [FilesKit](https://github.com/tukuyomil032/FilesKit), a package of its own (MIT): the views, toolbar, file operations, undo, general icons and their English and Japanese texts. It knows nothing about servers. FilesKit's [docs](https://github.com/tukuyomil032/FilesKit/tree/main/docs) have the guides and the API reference. FilesKit does not watch the folder: code outside the Files view that changes a server's files calls `AppState.filesChanged(_:)`, and the open list is read again. The assistant's tools do this.

This app adds the rest in `native/Sources/MCVector/Files/`:

- `MCVectorFileSystem` reads and changes files through the Rust core, and `FilesHost` holds one server's model, open file and Check Format.
- `FilesView` shows `FilesBrowser`, the editor or the NBT viewer, and gives the browser Minecraft's facts, Check Format and the server's actions.
- `MinecraftIcons` adds Minecraft's icons and file kinds.
- `MCVectorFileSystemTests` runs the same steps on the core and on FilesKit's `LocalFileSystem` and compares the results. When you change file handling in one, change the other.

To work on both at once, use a local checkout of FilesKit:

```sh
swift package --package-path native --scratch-path native/.build/swift edit FilesKit --path <path to FilesKit>
swift package --package-path native --scratch-path native/.build/swift unedit FilesKit
```
