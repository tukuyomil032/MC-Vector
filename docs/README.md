# MC-Vector documentation

Guides for everyone who uses MC-Vector, and documents about how it works inside for everyone who changes it, people and AI agents alike.

[日本語のガイド](ja/README.md)

- [Use MC-Vector](#use-mc-vector)
- [How it fits together](#how-it-fits-together)
- [Where to start](#where-to-start)
- [All documents](#all-documents)
- [Good to know](#good-to-know)
- [How the documents are kept up to date](#how-the-documents-are-kept-up-to-date)

## Use MC-Vector

| I want to | Guide |
|---|---|
| Install MC-Vector and open it | [Install and open](guide/install.md) |
| Create a server and join it | [Your first server](guide/first-server.md) |
| Let the AI assistant do something | [Ask the AI assistant](guide/assistant.md) |
| Find files and change a configuration | [Files and the editor](guide/files.md) |
| Install and update plugins or mods | [Plugins and mods](guide/plugins.md) |
| Decide who can join | [Players](guide/players.md) |
| Back up a server and restore it | [Backups](guide/backups.md) |
| Play with friends over the internet | [Play with friends over the internet](guide/public-access.md) |
| Connect several servers | [Connect several servers](guide/proxy.md) |
| Change settings, the Minecraft version, or update the app | [Settings and updates](guide/settings.md) |
| Solve a problem | [When something goes wrong](guide/troubleshooting.md) |

## How it fits together

```mermaid
flowchart TD
    L["Launch<br/>lock, core, server list"] --> W[Main window]
    W --> SV["Servers<br/>create, start, console"]
    W --> MA["Files, plugins,<br/>players, backups"]
    W --> AI[AI assistant]
    W --> ST[Settings window]
    SV --> CC[CoreClient]
    MA --> CC
    AI -->|"the same functions,<br/>as far as the user allows"| CC
    ST --> CC
    CC --> C["Rust core<br/>mcvector-core"]
    T["Tauri edition"] --> C
    C --> J[Java and ngrok]
    C --> D[("Data folder")]
```

MC-Vector has two editions: the Native edition for macOS in SwiftUI, and the Tauri edition for macOS and Windows in React. Both use the same Rust core and the same data. These documents describe the Native edition and the core. [TAURI.md](TAURI.md) has the other edition.

## Where to start

Read [STRUCTURE.md](STRUCTURE.md) first. Then follow the row that fits your change.

| To change | Read in this order |
|---|---|
| Starting, stopping or creating servers | [SERVERS.md](SERVERS.md), [JAVA.md](JAVA.md), [CORE.md](CORE.md) |
| A setting of a server | [SERVER_SETTINGS.md](SERVER_SETTINGS.md), [SETTINGS.md](SETTINGS.md) |
| A setting of the app | [SETTINGS.md](SETTINGS.md), [LOCALIZATION.md](LOCALIZATION.md) |
| The Files view or the editor | [FILES.md](FILES.md), [EDITOR.md](EDITOR.md) |
| What the assistant can do | [ASSISTANT.md](ASSISTANT.md), then the document of the feature |
| How something looks or moves | [DESIGN.md](DESIGN.md), [CAPTURES.md](CAPTURES.md) |
| The Rust core | [CORE.md](CORE.md), then the document of the feature |
| Windows, launching or quitting | [APP_LIFECYCLE.md](APP_LIFECYCLE.md) |
| The tour, the setup guide or What's New | [ONBOARDING.md](ONBOARDING.md), [CAPTURES.md](CAPTURES.md) |
| The Tauri edition | [TAURI.md](TAURI.md), [DEVELOPMENT.md](DEVELOPMENT.md#tauri-edition) |

## All documents

### Structure

| Document | About |
|---|---|
| [STRUCTURE.md](STRUCTURE.md) | The repository, the modules, where data is saved, where to change what |
| [APP_LIFECYCLE.md](APP_LIFECYCLE.md) | Launching, one edition at a time, switching views, unsaved changes, quitting |
| [CORE.md](CORE.md) | Errors, paths, downloads, locks and secrets in the Rust core |
| [TAURI.md](TAURI.md) | The Tauri edition and what it shares |

### Servers

| Document | About |
|---|---|
| [SERVERS.md](SERVERS.md) | Creating, importing, starting, stopping, the console and the dashboard |
| [SERVER_SETTINGS.md](SERVER_SETTINGS.md) | Settings of a server, `server.properties`, changing the version |
| [JAVA.md](JAVA.md) | Installing Java, and which one a server gets |
| [BACKUPS.md](BACKUPS.md) | Creating, restoring and automatic backups |
| [PLUGINS.md](PLUGINS.md) | Searching, installing and updating plugins and mods |
| [PLAYERS.md](PLAYERS.md) | Allowlist, operators and bans |
| [NETWORK.md](NETWORK.md) | Proxy networks and ngrok |
| [FILES.md](FILES.md) | The Files view, Minecraft's files, the NBT viewer |
| [EDITOR.md](EDITOR.md) | Suggestions, explanations and checks in the text editor |

### The app

| Document | About |
|---|---|
| [ASSISTANT.md](ASSISTANT.md) | Providers, tools, approvals and history of the AI assistant |
| [DESIGN.md](DESIGN.md) | Glass, motion, messages, the toolbar and shared parts |
| [SETTINGS.md](SETTINGS.md) | The Settings window and all saved keys |
| [ONBOARDING.md](ONBOARDING.md) | The welcome tour, the setup guide and What's New |
| [LOCALIZATION.md](LOCALIZATION.md) | Texts in English and Japanese |

### Working on it

| Document | About |
|---|---|
| [DEVELOPMENT.md](DEVELOPMENT.md) | Setting up, daily commands, checks before a commit |
| [BUILD.md](BUILD.md) | Building, signing and generated files |
| [TESTING.md](TESTING.md) | Unit tests and CI |
| [CAPTURES.md](CAPTURES.md) | Checking, photographing and filming the running app |
| [UPDATES.md](UPDATES.md) | Sparkle, channels and update feeds |
| [RELEASES.md](RELEASES.md) | Publishing a version, and what to do when it fails |

## Good to know

These points surprise most people at first.

- **Only one edition runs at a time**, because both write the same data.
- **A debug build has its own data folder**, so your real servers are safe.
- **Build the Native app with `native/build.sh`.** `swift build` alone and Xcode cannot, because the app links the Rust library.
- **Deleting a file in the Files view moves it to the Trash**, but deleting a server removes it for good.
- **The server stands still during a backup**, so that the files fit together.
- **A JAR without a checksum is never installed.** This is why Fabric, Forge and NeoForge need their JAR by hand.
- **The assistant works on one server per conversation** and cannot name another one.

## How the documents are kept up to date

- **A change and its document belong in the same pull request.** Describe the app as it is now.
- **`bun run docs:check` checks them**, and CI does the same: links, headings, images, that every named file exists, and that each guide matches its Japanese version.
- **Two lists come from the code**: the assistant's tools in [ASSISTANT.md](ASSISTANT.md#tools) and the error codes in [CORE.md](CORE.md#error-codes). `bun run docs:generate` writes them, and the check fails when they are out of date.

For AI agents: never edit `Generated/`, `Localizable.xcstrings` or a list between `generated:` comments by hand. [BUILD.md](BUILD.md#other-generated-files) names the script for each.
