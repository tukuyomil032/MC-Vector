<p align="center"><img src="docs/images/readme/en/banner.webp" alt="MC-Vector, with its Plugins, Files and Dashboard views"></p>

<h3 align="center">Run your own Minecraft servers. No terminal needed.</h3>

<p align="center"><b>English</b> · <a href="README.ja.md">日本語</a></p>

<p align="center">
  <a href="https://github.com/tukuyomil032/MC-Vector/releases"><img src="https://img.shields.io/github/v/release/tukuyomil032/MC-Vector?filter=native-v*&label=version&color=2f81f7" alt="Newest version"></a>
  <img src="https://img.shields.io/badge/macOS_15%2B-Windows_10%2B-555" alt="macOS 15 or later, Windows 10 or later">
  <a href="#license"><img src="https://img.shields.io/badge/license-MIT_%2F_AGPLv3-555" alt="MIT and AGPLv3"></a>
</p>

<p align="center"><a href="#mac"><b>Install on Mac</b></a> · <a href="#windows"><b>Windows</b></a> · <a href="#documentation"><b>Documentation</b></a></p>

https://github.com/user-attachments/assets/438a1751-0cb1-488f-b4e7-2d3b8a502602

MC-Vector creates, starts and looks after Minecraft servers on your own computer. Tell the assistant what you want, check what it is about to change, and approve it.

## Press start, and watch it run

CPU, memory and TPS are drawn live, and the console is one click away.

<p align="center"><img src="docs/images/readme/en/server.webp" alt="A server starts, its CPU and memory charts fill, and the console opens"></p>

## Plugins in one click

Search Modrinth, Hangar and SpigotMC in one place. MC-Vector shows what fits your server's version and installs it.

<p align="center"><img src="docs/images/readme/en/plugins.webp" alt="WorldEdit is found and installed"></p>

## Your server's files, as in Finder

Browse them as icons, a list, columns or a gallery. Move, rename and compress files without leaving the app.

<p align="center"><img src="docs/images/readme/en/files.webp" alt="The Files view changes from a list to icons and to a gallery"></p>

## An editor that knows Minecraft

Type a few letters of a setting. The editor completes it and explains what it does, its default, and when it was added.

<p align="center"><img src="docs/images/readme/en/editor.webp" alt="The editor completes the hardcore setting and offers its values"></p>

## Back up before you break something

Save the whole server by hand or on a schedule, and go back whenever you like.

<p align="center"><img src="docs/images/readme/en/backups.webp" alt="A backup is created and appears in the list"></p>

## Choose your AI

The assistant works with Claude and Codex. On macOS 26, Apple Intelligence can answer right on your Mac.

<p align="center"><img src="docs/images/readme/en/apple-intelligence.webp" alt="Apple Intelligence lists the installed plugins"></p>

## And also

- Invite friends through ngrok, without opening a port on your router
- Join servers into one network with Velocity, Waterfall or BungeeCord
- Get the Java version that your server needs
- Manage the allowlist, operators and bans
- Use it in English or Japanese

## Install

### Mac

```sh
brew tap tukuyomil032/mc-vector https://github.com/tukuyomil032/MC-Vector
brew install --cask tukuyomil032/mc-vector/mc-vector-native
```

Or download `MC-Vector_Native` as a ZIP from [Releases](https://github.com/tukuyomil032/MC-Vector/releases?q=native) and drag the app into **Applications**. It needs macOS 15 or later.

**The first time you open it**, macOS blocks the app, because it is not notarized by Apple. Open **System Settings › Privacy & Security**, scroll down, and click **Open Anyway**.

### Windows

```sh
scoop bucket add tukuyomil032 https://github.com/tukuyomil032/homebrew-tap
scoop install mc-vector
```

Or run the installer from [version 2.1.0](https://github.com/tukuyomil032/MC-Vector/releases/tag/v2.1.0), which then updates itself. It needs Windows 10 or later.

<details>
<summary>Update, uninstall, or use the Tauri edition on a Mac</summary>

MC-Vector updates itself. To update through Homebrew instead:

```sh
brew upgrade --cask --greedy-auto-updates tukuyomil032/mc-vector/mc-vector-native
```

Uninstalling keeps your servers and settings on the disk:

```sh
brew uninstall --cask tukuyomil032/mc-vector/mc-vector-native   # Mac
scoop uninstall mc-vector                                       # Windows
```

The Tauri edition also runs on macOS 10.15 or later:

```sh
brew install --cask tukuyomil032/mc-vector/mc-vector
```

If you installed it from `tukuyomil032/tap` before, remove that one first:

```sh
brew uninstall --cask tukuyomil032/tap/mc-vector
```

</details>

## Two editions

| | Native | Tauri |
|---|---|---|
| For | macOS 15 or later | Windows 10 or later, macOS 10.15 or later |
| Made with | SwiftUI | React |
| AI assistant | Yes | No |

What you see above is the Native edition. On a Mac, both use the same servers and settings, so you can switch. Only one can run at a time.

## Documentation

- [Guides](docs/README.md#use-mc-vector), one for each thing you want to do
- [How MC-Vector works](docs/README.md#how-it-fits-together), for developers and AI agents
- [Contributing](CONTRIBUTING.md)

## Acknowledgments

The assistant is built on [Droppy Code](https://getdroppycode.app) and the opening film on [GlassIntroKit](https://github.com/Jiaxu-Li/GlassIntroKit). MC-Vector also uses [Tauri](https://tauri.app/), [React](https://react.dev/), [Sparkle](https://sparkle-project.org/), [STTextView](https://github.com/krzyzanowskim/STTextView) and [Aurora](https://github.com/tornikegomareli/Aurora).

MC-Vector is not an official Minecraft product and is not approved by or associated with Mojang or Microsoft.

## License

The Tauri edition and the shared Rust crates (`crates/`) are licensed under the **MIT License** - see the [LICENSE](LICENSE) file for details.

The native macOS edition (`native/`) is licensed under the **GNU GPL v3.0 or later**. Its AI assistant is a modified version of Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app, licensed under the **GNU AGPL v3.0** with additional terms under section 7, so the native app as distributed is conveyed under the terms of the AGPLv3. See [native/README.md](native/README.md#license).
