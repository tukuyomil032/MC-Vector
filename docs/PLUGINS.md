# Plugins and mods

How MC-Vector searches for plugins and mods, installs and updates them, and manages the installed files. [All documents](README.md)

The view is in `native/Sources/MCVector/Plugins/`. The core searches the sites, plans each installation and replaces the files in `crates/mcvector-core/src/plugins/`.

- [Entry points](#entry-points)
- [Who does what](#who-does-what)
- [Sites and server software](#sites-and-server-software)
- [Searching](#searching)
- [Installing](#installing)
- [What the core decides](#what-the-core-decides)
- [Installed files](#installed-files)
- [Updating everything](#updating-everything)
- [README pages](#readme-pages)
- [Storage](#storage)
- [Limits](#limits)
- [Rules to keep](#rules-to-keep)
- [Tests](#tests)

## Entry points

| Action | Where |
|---|---|
| Search and install | Browse tab of the Plugins view, AI assistant |
| Choose a version | Versions tab in the inspector, approval card of the assistant |
| Turn on or off, update, uninstall, show in Finder | Installed tab, AI assistant |
| Update all | Installed tab |
| Allow downloads without a checksum | Settings › General |

For Fabric, Forge and NeoForge the view is called Mods and works in `mods/`. For everything else it works in `plugins/`.

## Who does what

### Swift

The files are under `native/Sources/MCVector/Plugins/` unless the table says otherwise.

| Type | File | Role |
|---|---|---|
| `PluginsModel` | `PluginsModel.swift` | Search, details, installation, installed files and updates of one server. |
| `PluginsView` | `PluginsView.swift` | The two tabs. |
| `PluginCard`, `InstalledRow` | `PluginCards.swift` | One search result and one installed file. |
| `PluginInspector` | `PluginInspector.swift` | Details with the tabs Info, README and Versions. |
| `PluginVersionList` | `PluginVersionList.swift` | The list of versions, used by the inspector and the assistant. |
| `PluginInstallSheet` | `PluginInstallSheet.swift` | The question before an installation, with dependencies and warnings. |
| `PluginReadmeView` | `PluginReadmeView.swift` | Shows a README without running scripts. |
| `PluginsToolbarSwitches` | `PluginsToolbarSwitches.swift` | The switches for tab and site in the window toolbar. |
| `CoreClient` | `native/Sources/MCVectorCore/CoreClient+Plugins.swift` | The plugin functions of the core. |

### Rust

The modules are under `crates/mcvector-core/src/plugins/`.

| Module | Role |
|---|---|
| `catalog/` | One module per site, and the shared HTTP rules. |
| `model.rs` | One format for projects, versions and categories of all sites. |
| `readme.rs` | Turns a README into safe HTML. |
| `installer/mod.rs` | `PluginInstaller`: plans and runs an installation. |
| `installer/installed.rs` | Lists installed files and finds updates. |
| `installer/transaction.rs` | Replaces files so that a crash can be undone. |

## Sites and server software

| Software | Modrinth | Hangar | SpigotMC |
|---|---|---|---|
| Paper, LeafMC, Waterfall, Velocity | yes | yes | yes |
| Other plugin servers and BungeeCord | yes | no | yes |
| Fabric, Forge, NeoForge | yes | no | no |

`server_support` decides this, together with the folder and the loader. SpigotMC is read through the Spiget API.

## Searching

- **Typing starts a search after a short pause.** Results of an older search are dropped when they arrive late.
- **One page has 24 results.** Depending on the setting, the next page loads at the end of the list, or there are page numbers.
- **Results can be sorted** by relevance, downloads, name or compatibility, and filtered by a category of the site.
- **The badge** says whether a project fits the server: compatible, incompatible or unknown.
- **The view keeps its state per server** only while it is open. Going to another view starts a new search.

## Installing

```mermaid
sequenceDiagram
    participant U as User
    participant M as PluginsModel
    participant C as Rust core
    participant S as Site

    U->>M: Install
    M->>C: preparePluginInstall
    C->>S: version, files, dependencies
    C-->>M: PluginInstallPreview with a token
    M->>U: files, dependencies, warnings
    U->>M: confirm
    M->>C: executePluginInstall with the token
    C->>S: download and verify
    C->>C: replace the files in one transaction
    C-->>M: progress and result
```

- **Without a chosen version** the newest one that fits the server is installed. A version from the list replaces an installed copy.
- **Required dependencies** are part of the plan. The user sees them and confirms them together.
- **A token is valid for 5 minutes and works once.** It belongs to this server with the files it had when the plan was made. If something changed in between, the user has to start again.
- **The user never gives a URL or path.** The core takes both from the site's answer and its own rules.
- **Download rules:** HTTPS only, known hosts of the site, a limited size, a checksum, and a file that really is a JAR.
- **A new plugin is loaded at the next start of the server.**

## What the core decides

`PluginInstallPolicy` tells the app what to do with a plan.

| Policy | Meaning | What the user sees |
|---|---|---|
| `ExternalDownload` | The file is on another website. | Instructions and a link |
| `IncompletePreview` | The site gave no usable file. | The plugin cannot be installed |
| `Incompatible` | A file does not fit the server. | The plugin cannot be installed |
| `UnverifiedBlocked` | No checksum, and such downloads are not allowed. | A hint to the setting |
| `Confirm` | The installation can go ahead. | The question, with warnings for unknown compatibility and missing checksums |

SpigotMC publishes no checksums. Plugins from there need "allow downloads without a checksum" in the settings. Paid plugins and those hosted elsewhere are always an external download.

## Installed files

- **The list is the folder itself.** Files that the user put there by hand are included and marked as local.
- **The origin of an installed file** (site, project, version, SHA-256) is saved next to the files. If the file was changed since, it counts as local.
- **Turning a plugin off** renames `name.jar` to `name.jar.disabled`. Minecraft then ignores it.
- **The check for updates runs after the list is shown.** It does not hold the server's lock, so starting and stopping never wait for it.
- **Uninstalling** deletes the file. The plugin's own folder with its settings stays.

## Updating everything

`bulkUpdatePlugins` updates one file after another. It skips a file instead of asking, and the result names the reason:

- it was installed by hand or is already current,
- its compatibility is unknown,
- it needs a new dependency that the user would have to confirm,
- it is hosted elsewhere, or has no checksum and such downloads are not allowed.

Cancel works between two files. An installation that has begun is completed.

## README pages

- **The core makes the HTML safe.** Scripts, styles, frames, forms and event handlers are removed. Images, links, tables and code stay.
- **JavaScript is off in the web view.** Every link opens in the default browser.

## Storage

Paths are relative to the data folder.

| Path | Content |
|---|---|
| `servers/<uuid>/plugins/`, `servers/<uuid>/mods/` | The files themselves |
| `.mcvector-plugin-origins.json` in that folder | Where each file came from |
| `.mc-vector-install-<uuid>/` in that folder | A running installation with its `journal.json`, removed afterwards |
| `config.json` | Whether downloads without a checksum are allowed |

`plugins.paging` and `plugins.headerLayout` in `UserDefaults` hold how the view reads further pages and where its search controls are.

## Limits

| What | Value | Constant |
|---|---|---|
| One file | 512 MB | `MAX_ARTIFACT_BYTES` |
| Files in one plan | 128 | `MAX_GRAPH` |
| Lifetime of a plan | 5 minutes | `PLAN_LIFETIME` |
| An answer from a site | 8 MB | `MAX_BODY_BYTES` |
| Update checks at once | 4 | `CONCURRENT_LOOKUPS` |

## Rules to keep

- **Show the plan before running it.** `executePluginInstall` only accepts the dependencies that were in the preview.
- **Never repeat a used token.** Prepare a new plan and show it again.
- **A checksum proves that the file arrived unchanged.** It says nothing about whether the plugin is safe, so texts must not claim that.
- **Recover before reading the folder.** An interrupted installation is undone or finished from its journal first.
- **Identify a row by its name without `.disabled`.** Otherwise the row would disappear and a new one appear when a plugin is switched.
- **Add a new site in `catalog/`**, with its hosts in `catalog/http.rs` and in the installer's list of download hosts.

## Tests

| What | Where |
|---|---|
| Model, cards, inspector, versions and sheets | `native/Tests/MCVectorTests/Plugins/` |
| Calls through the bridge | `native/Tests/MCVectorCoreTests/CoreClient+PluginsTests.swift` |
| Plans, transactions and recovery | `crates/mcvector-core/src/plugins/installer/tests.rs` |
| Installing a real plugin in the running app | `VERIFY-real-plugins`, see [CAPTURES.md](CAPTURES.md) |

Run them with `native/test.sh --swift-only --filter Plugin` or `cargo test -p mcvector-core plugins`.

Related: [CORE.md](CORE.md), [FILES.md](FILES.md), [ASSISTANT.md](ASSISTANT.md), [SETTINGS.md](SETTINGS.md).
