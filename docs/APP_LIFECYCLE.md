# App lifecycle

How MC-Vector Native starts, keeps the other edition out, switches between views, protects unsaved changes and quits. [All documents](README.md)

The entry point is `native/Sources/MCVector/MCVectorApp.swift`. App-wide state is in `native/Sources/MCVector/App/`, the main window in `native/Sources/MCVector/Shell/`. The lock is in `crates/mcvector-core/src/instance_lock.rs`.

- [Entry points](#entry-points)
- [Who does what](#who-does-what)
- [Launching](#launching)
- [One edition at a time](#one-edition-at-a-time)
- [Windows and commands](#windows-and-commands)
- [Switching views](#switching-views)
- [Unsaved changes](#unsaved-changes)
- [What the window greets with](#what-the-window-greets-with)
- [Quitting](#quitting)
- [Storage](#storage)
- [Rules to keep](#rules-to-keep)
- [Tests](#tests)

## Entry points

| Action | Where |
|---|---|
| Open a view of the selected server | Sidebar, command palette (`⌘K`), `⌃Tab` and `⌃⇧Tab` for the next and previous one |
| Open the proxy network, the guides | Sidebar, command palette and the views that link to them |
| Open the app's settings | `⌘,` |
| Open the selected server's settings | `⌘;` |
| Check for updates | App menu, Settings |
| Quit | `⌘Q` or closing the last window |

## Who does what

### Swift

The files are under `native/Sources/MCVector/`.

| Type | File | Role |
|---|---|---|
| `Launcher`, `Preflight` | `MCVectorApp.swift` | Take the lock and start the core before SwiftUI starts. |
| `OtherEditionAlert`, `StartupFailureAlert` | `StartupAlerts.swift` | The two alerts that end a launch. |
| `MCVectorApp` | `MCVectorApp.swift` | Windows, menu commands and the objects every view can read. |
| `AppDelegate` | `MCVectorApp.swift` | Global shortcuts, automatic backups and the questions before quitting. |
| `AppState` | `App/AppState.swift` | Servers, selected server, current route, open sheet and pending leave. |
| `AppRoute` | `App/AppRoute.swift` | The list of views. |
| `RootView` | `Shell/RootView.swift` | Sidebar, content, sheets and toasts of the main window. |
| `ContentRouter` | `Shell/ContentRouter.swift` | Which screen a route shows, and how screens change. |
| `MainWindowClosing` | `Shell/MainWindowClosing.swift` | Asks before the main window closes. |
| `QuitConfirmation` | `Runtime/QuitConfirmation.swift` | The quit questions, as system alerts. |
| `GlobalHotKeys` | `App/GlobalHotKeys.swift` | `⌘⇧S` and `⌘⇧R`, which also work while another app is in front. |

### Rust

| Module | Role |
|---|---|
| `instance_lock.rs` | The lock and the record of who holds it. |
| `paths.rs` | Finds the data folder. |
| `config.rs` | Reads the language before the first window. |

## Launching

```mermaid
flowchart TD
    A["Launcher.main"] --> B["Preflight.run"]
    B --> C{"CoreClient.start"}
    C -- ready --> D[Set language and app version]
    D --> E["MCVectorApp.main"]
    E --> F["RootView loads the servers"]
    C -- held by the other edition --> G[OtherEditionAlert]
    G --> X[Exit without reading any data]
    C -- error --> H[StartupFailureAlert]
    H --> Y[Exit with status 1]
```

1. `CoreClient.start` takes the lock, opens the registry and finishes or undoes an interrupted change of a server JAR. Only then can a server be started.
2. The language comes from `config.json`. After a refused launch the app uses the system language instead, because it must not read the other edition's data.
3. `MCVectorApp` creates the app-wide objects. `WhatsNewCoordinator` comes before `AppUpdater`, because it leaves the trace that tells an update from a first launch.
4. `AppDelegate.attach` subscribes `ServerRuntime` to the core, starts the automatic backups and registers the global shortcuts.
5. `RootView` loads the servers and decides whether to greet the user.

- **The check runs before SwiftUI starts.** An alert from the app delegate would come too late, because SwiftUI already creates windows while the alert is open.
- **A failed start ends the app.** Without the lock and the registry nothing is safe to show.

## One edition at a time

Both editions read and write the same data, so the second one to start must not touch it.

- **The lock is a system file lock** on `.mcvector-instance.lock`. The system releases it when the process ends, also after a crash, so a leftover file never blocks a launch.
- **The owner is written next to it**, in `instance-lock.owner.json`: edition, process ID, bundle ID, path and start time.
- **The second app shows who holds the lock** and offers to bring that app to the front or to quit. Both end the second app.
- **The lock file is never deleted or emptied while opening it**, because another process may hold it.
- **Debug builds have their own data folder** and therefore their own lock. A debug build and a released app can run side by side.

## Windows and commands

| Window | Size | Notes |
|---|---|---|
| Main | 1200 × 800, at least 720 × 520 | One window with sidebar and content |
| Settings | 900 × 680 | App settings and server settings, see [SETTINGS.md](SETTINGS.md) |
| Assistant | 560 × 760 | The assistant outside the main window, see [ASSISTANT.md](ASSISTANT.md) |
| UI Playground, Files Sample | | Debug builds only, in the Develop menu |

- **Window restoration is off** for the main window, because AppKit crashed while it laid out a restored toolbar.
- **The global shortcuts** use Carbon hot keys, which need no permission. They act on the selected server.

## Switching views

`AppState.navigate(to:)` is the way to another view. `ContentRouter.screen` then decides what to show, in this order:

1. Views that belong to no server: the proxy network and the two guides.
2. The state of the server list: loading, failed, or no servers yet.
3. The selected server's view, or a hint to select one.

- **Server views** are `dashboard`, `console`, `users`, `files`, `plugins` and `backups`, in the order of the sidebar. `⌃Tab` cycles through them.
- **`properties` and `generalSettings` are routes too**, but `navigate` opens the Settings window for them.
- **Files keeps its state per server.** `files(for:)` returns the same `FilesHost`, so the open folder is still there after a visit to another view.
- **Plugins starts fresh on each visit.** `shownPlugins` is derived from the route, so its toolbar switches appear in the same update as the view. AppKit crashed when they came one pass later.
- **Screens cross-fade** when `contentKey` changes. Views with a table only fade, because a table must not move during a transition.
- **With the assistant panel open there is no cross-fade.** The layout would never settle.

## Unsaved changes

The file editor tells `AppState` about unsaved text through `hasUnsavedEditor` and `isEditorSaving`. Everything that would close the editor asks first.

```mermaid
flowchart TD
    A["Another view, another server,<br/>close the file or the window"] --> S{A save is running?}
    S -- yes --> F[Stay, nothing is asked]
    S -- no --> B{Unsaved text?}
    B -- no --> D[Leave]
    B -- yes --> C["pendingLeave opens the question"]
    C -- save --> W[Save the file]
    W --> E["performLeave"]
    C -- discard --> E
    E --> D
    C -- cancel --> F
```

- **`PendingLeave` remembers where the user wanted to go**, and `performLeave` goes there after the answer.
- **Closing the window** goes through `MainWindowClosing`. The editor's question comes first. If it was the last window, the app then quits, which asks about running servers.
- **The Settings window asks for itself** when server settings are unsaved. See [SERVER_SETTINGS.md](SERVER_SETTINGS.md).

## What the window greets with

At most one of these opens at a launch: the welcome tour, the setup guide or What's New. `RootView.greet` decides. [ONBOARDING.md](ONBOARDING.md) has the rules.

## Quitting

```mermaid
flowchart TD
    Q["⌘Q or last window closed"] --> U{"Unsaved text or<br/>server settings?"}
    U -- yes --> UA{Discard?}
    UA -- no --> K[Stay open]
    U -- no --> S
    UA -- yes --> S{"Server starting,<br/>running or stopping?"}
    S -- no --> SD
    S -- yes --> SA{Stop and quit?}
    SA -- no --> K
    SA -- yes --> SD["CoreClient.shutdownAllServers"]
    SD --> END[Quit]
```

- **`shutdownAllServers` works in a fixed order**: automatic backups, all servers, then the ngrok tunnel. Each server gets the same 20 seconds as with Stop.
- **The app stays open until that is done.** `applicationShouldTerminate` answers later, and a second `⌘Q` in the meantime changes nothing.
- **It also runs when no server does**, because the ngrok tunnel can be open alone.
- **The reply goes to the run loop, not to the main queue.** Closing the window quits from a block on that queue, and nothing else on it runs until AppKit has the reply.
- **The questions are system alerts**, because they must also work while no window is open.

## Storage

| Where | Content |
|---|---|
| `.mcvector-instance.lock` in the data folder | The lock |
| `instance-lock.owner.json` in the data folder | Who holds it |
| `config.json` in the data folder | Language and update channel, shared with the Tauri edition |

The selected server and view are not saved. The app starts with the first server.

## Rules to keep

- **Start the core before `MCVectorApp.main`.** Nothing may read data before the lock is held.
- **Use `navigate` and `selectServer`, never set the route yourself.** They hold for the unsaved-changes question.
- **Ask while the window is still there.** A question after the window closed would have no text to go back to.
- **Create `WhatsNewCoordinator` before `AppUpdater`.** Otherwise a first launch looks like an update.
- **Open the command palette as a panel, not as a toolbar search field.** AppKit's sheet for customizing the toolbar crashed while it measured that field.

## Tests

| What | Where |
|---|---|
| Routes, pending leaves, models per server | `native/Tests/MCVectorTests/App/` |
| Which screen appears, closing the last window | `native/Tests/MCVectorTests/Shell/` |
| The quit questions | `native/Tests/MCVectorTests/Runtime/` |
| The lock | `crates/mcvector-core/src/instance_lock.rs` |
| Launching, quitting and launching again | `E2E-relaunch` in `native/scripts/e2e.sh` |
| Every route and Settings | `E2E-navigate` |
| Quitting with a running server or an open tunnel | `VERIFY-quit-server`, `VERIFY-quit-tunnel` |
| Closing with unsaved changes | `VERIFY-close-unsaved`, `VERIFY-close-unsaved-settings` |

Related: [STRUCTURE.md](STRUCTURE.md), [SERVERS.md](SERVERS.md), [SETTINGS.md](SETTINGS.md), [ONBOARDING.md](ONBOARDING.md), [CORE.md](CORE.md).
