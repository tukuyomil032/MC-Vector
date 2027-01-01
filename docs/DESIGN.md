# Design

How the Native edition looks and moves: glass, motion, messages, the toolbar and the shared parts. [All documents](README.md)

MC-Vector uses the system's own controls where they exist, and [GlassKit](https://github.com/tukuyomil032/GlassKit) for glass and motion. GlassKit draws Liquid Glass on macOS 26 and a matching look on macOS 15. Its own documents explain each part. This document covers how the app uses it.

- [Where the parts are](#where-the-parts-are)
- [Glass](#glass)
- [Motion](#motion)
- [Messages and questions](#messages-and-questions)
- [Toolbar](#toolbar)
- [Command palette and shortcuts](#command-palette-and-shortcuts)
- [Shared parts](#shared-parts)
- [UI Playground](#ui-playground)
- [Rules to keep](#rules-to-keep)
- [Tests](#tests)

## Where the parts are

Folders are relative to `native/Sources/MCVector/`.

| Folder | Content |
|---|---|
| `Shell/` | Main window: `RootView` with sidebar and content, `ContentRouter` with the views, `ServerStatusStyle` with the status colors. |
| `Sidebar/` | `SidebarView` with the views and servers. |
| `Toolbar/` | `ServerToolbar` and the command palette. |
| `Feedback/` | Toasts, alerts, prompts and notifications. |
| `Shared/` | Parts that several views use. |
| `App/AppGlass.swift` | How GlassKit behaves in this app. |
| `Playground/` | The UI Playground of debug builds. |

## Glass

- **Every window's root has `.appGlass(haptics:)`.** It sets Apple's own press effect and the user's choice for haptics. A window without it would use GlassKit's defaults.
- **Buttons use `glassButtonStyle`.** The system's bordered styles are not used in the app, and a test checks this.
- **Search fields, pickers and lists of choices** come from GlassKit: `GlassSearchField`, `GlassSegmentedPicker`, `GlassChoiceButton` and `GlassChoiceList`.
- **Sheets have the standard background.** Glass is for controls that float over content.
- **In the toolbar, use the system's controls.** macOS 26 draws them in glass itself. This is why the Plugins view puts its switches there.
- **The assistant has glass of its own**, since its modules do not depend on GlassKit. `AssistantGlassBridge` passes GlassKit's look on to it.

## Motion

GlassKit's `Motion` has one animation for each purpose, so the whole app moves alike.

| Animation | For |
|---|---|
| `Motion.standard` | Changing views, showing and hiding parts |
| `Motion.snappy` | Answers to a click or a selection |
| `Motion.spring` | Toasts, contents of sheets, things that arrive |
| `Motion.value` | Numbers that roll to a new value (`RollingNumber`, `RollingPercent`) |

| Transition | For |
|---|---|
| `.motionRise` | New content: fades in and rises a little |
| `.motionFade` | Views with a table or an AppKit text view |

- **Reduce Motion is built in.** All of these become short fades when it is on in the system settings.
- **Views with a table only fade.** Moving or scaling changes the size of the table in every frame, and it then measures its rows again while doing so. `AppRoute.hostsTable` names these views.
- **Views change without animation while the assistant is open.** With both views and the panel on screen, the window's layout did not settle and AppKit stopped the app.

## Messages and questions

`FeedbackCenter` is the one place for messages. Each window with its own messages has its own instance.

| Kind | Call | Shown as |
|---|---|---|
| Something worked, or a small problem | `toast(_:_:)` | A capsule below the toolbar for 2.5 seconds, 4 for warnings and errors |
| A failure to read | `showError(_:message:)` | An alert |
| A question | `confirm(title:…)` | An alert; for a dangerous action, Cancel is the default |
| A name or value | `prompt(title:…)` | A sheet with a text field |
| Something happened in the background | `notifyInBackground(title:body:)` | A macOS notification. Permission is asked for the first time. |
| A failure inside a sheet | `InlineErrorBanner` | A banner in the sheet |

- **Only one question is open at a time.** A new one cancels the one before.
- **An error inside a sheet stays in the sheet**, because a window cannot show an alert while a sheet covers it.
- **Questions are `async`.** The code that asks waits for the answer and goes on.

## Toolbar

`ServerToolbar` adds the title, the name of the server, and the items. The user can rearrange them, and macOS saves the layout for `mcvector.main`.

| Item | Shown |
|---|---|
| `plugins.source` and the Plugins switches | In the Plugins view |
| `server.start`, `server.restart`, `server.stop` | In a server's views |
| `assistant.open` | Always |
| `server.settings` | Always |

In the Files view, FilesKit's toolbar replaces this one while the browser shows. The server's buttons are then in its » menu.

AppKit is strict about changes of the toolbar, so these rules are important:

- **Add and remove an item as a whole.** An empty item has no size, and AppKit then throws an exception.
- **Change items in the same update as the view.** `AppState.shownPlugins` therefore follows from the route and not from `onAppear`.
- **Do not use a search field as a toolbar item.** The customization sheet crashes while measuring it, which is why search is in the views and in the command palette.
- **The main window does not restore its state** (`.restorationBehavior(.disabled)`), because AppKit crashed laying out the restored toolbar before the servers were loaded.

## Command palette and shortcuts

- **⌘K opens the palette** (`CommandPaletteSheet`). It changes the view or server, opens the settings, adds a server, and starts, stops or restarts the selected one.
- **The search** compares the title, the group and extra words, such as the English name of a view.
- **⌘⇧S and ⌘⇧R** start or stop and restart the server even when another app is in front (`GlobalHotKeys`). They need no permission.

## Shared parts

| Part | Use |
|---|---|
| `SettingsRow` | A row of a settings page: name, description behind an ⓘ, control |
| `SettingsTint` and the settings icon | One color per settings page |
| `StepIndicator` | Steps of a wizard |
| `InlineErrorBanner` | Errors in a sheet |
| `EqualColumns` | Columns of exactly the same width |
| `FittingScrollView` | A page that fills the window and scrolls only when it has to |
| `ServerStatusStyle` | Name and color of a server's status |

## UI Playground

Debug builds have **Develop › UI Playground** (⌥⌘P). It shows MC-Vector's own parts alone over a colorful background, with switches for the macOS 15 look, light and dark, and speed. Different designs of a part are built there side by side before one is chosen.

GlassKit's parts are in the Playground of its own package. To change GlassKit and the app together, see [BUILD.md](BUILD.md#local-packages).

## Rules to keep

- **Use `Motion` and not your own durations**, so that Reduce Motion works everywhere.
- **Color is never the only sign.** A status has a word, and a chosen tile has a thicker frame.
- **Use system colors**, so that views follow light and dark and the user's accent color.
- **What another app could use belongs in GlassKit.**

## Tests

| What | Where |
|---|---|
| No bordered system buttons | `native/Tests/MCVectorTests/Shared/ButtonStyleSourceTests.swift` |
| Messages and prompts | `native/Tests/MCVectorTests/Feedback/` |
| Toolbar and palette | `native/Tests/MCVectorTests/Toolbar/` |
| Shared parts | `native/Tests/MCVectorTests/Shared/` |
| Look of every view | Captures, see [CAPTURES.md](CAPTURES.md) |
| Customizing the toolbar | `VERIFY-customize-toolbar` |

Related: [SETTINGS.md](SETTINGS.md), [ONBOARDING.md](ONBOARDING.md), [FILES.md](FILES.md), [APP_LIFECYCLE.md](APP_LIFECYCLE.md).
