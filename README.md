# MC-Vector

[![CI](https://github.com/tukuyomil032/MC-Vector/workflows/CI/badge.svg)](https://github.com/tukuyomil032/MC-Vector/actions)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://opensource.org/licenses/MIT)
[![Version](https://img.shields.io/badge/version-2.1.1--beta.1-green.svg)](https://github.com/tukuyomil032/MC-Vector/releases)
[![GitHub stars](https://img.shields.io/github/stars/tukuyomil032/MC-Vector.svg?style=social)](https://github.com/tukuyomil032/MC-Vector/stargazers)

**Minecraft - Multi-Function Server Management Software**

MC-Vector is a powerful cross-platform desktop application for managing Minecraft servers with ease. Built with Tauri and React, it provides a modern, fast, and intuitive interface for server administration.

Contributions are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md) for setup, conventions, and the pull request process.

## Features

- 🗣 **Multi-Language Support** - Select either English or Japanese as the language to use within the app
- 🖥️ **Multi-Platform Support** - Works on macOS, Windows, and Linux
- 🎮 **Multiple Server Management** - Create and manage multiple Minecraft servers
- 🔌 **Plugin/Mod Browser** - Install plugins and mods directly from Modrinth, Hangar, and SpigotMC with one click
- 📊 **Real-Time Monitoring** - Dashboard with CPU usage, memory usage, and server status
- 💾 **Backup & Restore** - Create and restore server backups with ease
- 📁 **Built-in File Manager** - Edit server files directly in the app
- 👥 **User Management** - Manage whitelist, operators, bans, and IP bans
- 🌐 **Proxy Network Setup** - Easy proxy server configuration (BungeeCord, Velocity)
- 🔗 **Port Forwarding Elimination** - Ngrok integration for public access without port forwarding
- ☕ **Java Version Management** - Download, detect, select, and remove Java runtime versions
- 🔄 **Auto-Updater** - Keep MC-Vector up to date automatically

---
## One-liner install(recommended)

### macOS
```bash
brew tap tukuyomil032/mc-vector https://github.com/tukuyomil032/MC-Vector
brew install --cask tukuyomil032/mc-vector/mc-vector
```

This installs the Tauri edition. To install the native SwiftUI edition instead, use its separate Cask:

```bash
brew install --cask tukuyomil032/mc-vector/mc-vector-native
```

If you want the app in your user Applications folder, use this install command instead. This can allow the in-app updater to write the app bundle:

```bash
brew install --cask --appdir="$HOME/Applications" tukuyomil032/mc-vector/mc-vector
```

To update the Cask-managed app through Homebrew:

```bash
brew upgrade --cask --greedy-auto-updates tukuyomil032/mc-vector/mc-vector
```

For the Native edition:

```bash
brew upgrade --cask --greedy-auto-updates tukuyomil032/mc-vector/mc-vector-native
```

Both Casks track Stable releases. The Tauri edition can switch between its Stable and Beta update channels in Settings. The Tauri and Native editions share application data and cannot run at the same time. Uninstalling either edition keeps the shared data. Keep the tap installed while either Cask remains installed.
The Native Cask is published after the Swift edition's first stable release.

If MC-Vector is already installed from the previous `tukuyomil032/tap` Cask, migrate only that app to this tap:

```bash
brew uninstall --cask tukuyomil032/tap/mc-vector
brew install --cask tukuyomil032/mc-vector/mc-vector
```

Keep `tukuyomil032/tap` tapped if you use other apps from that repository.

### Windows
```bash
scoop bucket add tukuyomil032 https://github.com/tukuyomil032/homebrew-tap
scoop install mc-vector
```
## Uninstall

### macOS
```bash
brew uninstall --cask tukuyomil032/mc-vector/mc-vector
```

Or uninstall the Native edition:

```bash
brew uninstall --cask tukuyomil032/mc-vector/mc-vector-native
```

When neither edition is installed, remove the tap with:

```bash
brew untap tukuyomil032/mc-vector
```
### Windows
```bash
scoop uninstall mc-vector
scoop bucket rm tukuyomil032
```

#### Manual Installation

#### macOS
1. Download `MC-Vector.dmg` from [Releases](https://github.com/tukuyomil032/MC-Vector/releases)
2. Open the `.dmg` file
3. Drag MC-Vector to Applications
4. Launch MC-Vector from Applications

#### Windows

1. Download `MC-Vector-Setup.exe` from [Releases](https://github.com/tukuyomil032/MC-Vector/releases)
2. Run the installer
3. Follow the installation wizard
4. Launch MC-Vector from the Start menu

---

## Requirements

### For Users

- **macOS** 10.15+ / **Windows** 10+
- 4GB+ RAM recommended
- Java 17+ - 21 or 25 recommended (for running Minecraft servers)

---

## Quick Start

### For Users

1. **Download** the latest release from [Releases](https://github.com/tukuyomil032/MC-Vector/releases)
2. **Install** the application
3. **Launch** MC-Vector
4. **Create a server:**
   - Click "+ Add Server"
   - Set server name, software, version, port, and memory
   - Click "Create"
5. **Start your server** and enjoy!

For detailed usage instructions, see the [User Guide](https://mc-vector-docs.vercel.app/guide/getting-started/installation/).

## Development

Setup, commands, folder layout and the release process are in [docs/](docs/README.md). [CONTRIBUTING.md](CONTRIBUTING.md) covers branches, commits and pull requests.

---

## License

The Tauri edition and the shared Rust crates (`crates/`) are licensed under the **MIT License** - see the [LICENSE](LICENSE) file for details.

The native macOS edition (`native/`) is licensed under the **GNU GPL v3.0 or later**. Its AI assistant is a modified version of Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app, licensed under the **GNU AGPL v3.0** with additional terms under section 7, so the native app as distributed is conveyed under the terms of the AGPLv3. See [native/README.md](native/README.md#license).

---

## Acknowledgments

- Built with [Tauri](https://tauri.app/)
- UI powered by [React](https://react.dev/)
- Icons from [Lucide](https://lucide.dev/)

---

**Made with ❤️ by [tukuyomi032](https://github.com/tukuyomil032)**
