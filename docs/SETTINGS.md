# Settings window

How the Settings window works: its pages, search, unsaved changes, previews, and all keys the app saves. [All documents](README.md)

One window holds the app's settings and the settings of one server. The code is in `native/Sources/MCVector/Settings/`. What the server's settings mean is in [SERVER_SETTINGS.md](SERVER_SETTINGS.md).

- [Entry points](#entry-points)
- [Who does what](#who-does-what)
- [Pages](#pages)
- [Saving](#saving)
- [Search](#search)
- [Previews](#previews)
- [Saved keys](#saved-keys)
- [Adding a setting](#adding-a-setting)
- [Rules to keep](#rules-to-keep)
- [Tests](#tests)

## Entry points

| Action | Where |
|---|---|
| App settings | ⌘, or the app menu. Opens at About. |
| Settings of the selected server | ⌘; or the gear in the toolbar |
| A certain page or row | `AppState.settingsRequest`, for example from a notice |
| Back and forward | ⌘[ and ⌘] |

## Who does what

| Type | File | Role |
|---|---|---|
| `SettingsWindow` | `SettingsWindow.swift` | The window: server, page, unsaved changes, saving. |
| `SettingsSection`, `SettingsPage` | `SettingsNavigation.swift` | The two halves, App and Server, and their pages. |
| `SettingsRequest` | `SettingsNavigation.swift` | Asks for a server, a page and a row to show. |
| `PageHistory` | `SettingsNavigation.swift` | Visited pages for back and forward. |
| `SettingsSearch` | `SettingsSearch.swift` | All rows, and the search in them. |
| `AppGeneralPane` | `SettingsView.swift` | App › General. |
| `JavaPane`, `EditorSettingsPane`, `AssistantSettingsHub` | Files of the same names | The other pages of the app. |
| `GeneralSettingsModel` | `GeneralSettings/GeneralSettingsModel.swift` | Draft of a server's own settings. |
| `PropertiesModel` | `Properties/PropertiesModel.swift` | Draft of `server.properties`. |

## Pages

| Half | Pages |
|---|---|
| App (`AppPane`) | General, Java, Editor, AI Assistant, About |
| Server (`ServerPage`) | Server, Automation, Public Access |
| Server, `server.properties` (`PropertiesGroup`) | Game, World, Network, Management |

- **AI Assistant** leads to three pages of its own: General, Models and Permissions. Two of them come from Droppy Code, see [ASSISTANT.md](ASSISTANT.md#relation-to-droppy-code).
- **About** also has the updates, the welcome tour and the setup guide.
- **The server's pages** need a server. The card above them changes which one is edited, without changing the one in the main window.
- **Messages appear in this window.** It has its own `FeedbackCenter`.

## Saving

- **The app's settings are saved at once.** If saving fails, the control goes back to the saved value.
- **The server's settings are a draft.** A bar at the bottom shows unsaved changes, and ⌘S saves them.
- **General settings are saved before `server.properties`**, because a new port is also written into that file.
- **Changing the server, closing the window and quitting the app ask first** when there are unsaved changes: save, discard or cancel.
- **Public Access is saved at once**, see [NETWORK.md](NETWORK.md).

## Search

- **It finds** the titles of pages, the titles of rows, their descriptions and sections, and the keys of `server.properties`.
- **Both languages work**, whichever one the app uses.
- **Choosing a row** opens its page, scrolls to the row and highlights it for a moment.

`SettingsSearch.rows(of:)` lists the rows with the same keys that the pages use for their titles. That is how a result finds its row.

## Previews

Small drawings show what a setting does. They are in `Settings/Previews/` and use SwiftUI only.

| Preview | Shows |
|---|---|
| `AppWindowPreview` | The app's window with the chosen looks. It shows the view whose setting the pointer is on. |
| `BackupTimeline` | The next automatic backups |
| `ChunkDistancePreview` | View and simulation distance around a player |
| `MemoryBar` | The server's memory compared with the Mac's |
| `ServerListPreview` | The server in Minecraft's server list |
| `EditorTextPreview` | The theme, size and wrapping of the editor |
| Files ending in `Thumbnail` | One choice of a visual picker (`SettingsVisualPicker`) |

## Saved keys

### `config.json`

Both editions share this file. See [STRUCTURE.md](STRUCTURE.md#where-data-is-saved) for where it is.

| Field of `AppSettings` | Meaning |
|---|---|
| `locale` | Language, `en` or `ja` |
| `update_channel` | `stable` or `beta` |
| `allow_unverified_plugin_downloads` | Allows plugin files without a checksum |

### `UserDefaults`

Only the Native edition uses these.

| Key | Meaning | At first |
|---|---|---|
| `backups.layout` | Backups as `cards` or `table` | `cards` |
| `plugins.headerLayout` | Search bar of the Plugins view: `rows` or `field` | `rows` |
| `plugins.paging` | `infinite` scrolling or `pages` | `infinite` |
| `glass.haptics` | Taps on the trackpad when glass parts join or split | Off |
| `files.showHidden` | Hidden files | Off |
| `files.icons.files`, `files.icons.folders` | Style of the icons | Color |
| `files.view.default` | View of folders without one of their own | List |
| `files.view:<server>:<folder>` | View of one folder | |
| `files.iconSize`, `files.groupBy`, `files.toolbar.layout`, `files.favorites:<server>` | Kept by FilesKit | |
| `editor.…` | See [EDITOR.md](EDITOR.md#settings) | |
| `console-history:<server>` | Commands typed in the console | |
| `onboarding.tourVersion`, `onboarding.guideShown`, `whatsNew.seenVersion` | See [ONBOARDING.md](ONBOARDING.md#storage) | |
| `assistant.…` | See below | |

Sparkle and macOS save keys of their own, such as `SUHasLaunchedBefore` and the layout of the toolbar.

| Key with `assistant.` | Meaning | At first |
|---|---|---|
| `placementDefault` | Panel or window | Panel |
| `historySidebar` | Sidebar of the assistant's window | On |
| `defaultProvider` | Provider of a new conversation | Claude |
| `showReasoning` | The model's thoughts | On |
| `recentDownloadsPicker` | Newest downloads when attaching files | On |
| `showsWorkingCard` | Card while the model works | On |
| `timelineHapticStyle` | Haptics while moving through the chat | Soft |
| `approvalDetail` | How much an approval card shows | Standard |
| `markStyle` | Look of the assistant's mark | Gradient |
| `backdropOpacity` | How solid the background is | 0.5 |
| `toolPermissions` | Permissions that the user changed | |
| `disabledProviders`, `binaryPaths` | Providers that are off, and paths chosen by the user | |
| `models`, `lastModels`, `lastEfforts`, `modelCatalogs`, `preferences` | Models in the picker, last choices and the saved model lists | |

## Adding a setting

1. Decide where it is saved: in `config.json` only if the Tauri edition needs it too, otherwise in `UserDefaults`.
2. Add a `SettingsRow(key:)` to the page. The key is the title's translation key.
3. Add the title, and a description with the key `native.help.<key>`. See [LOCALIZATION.md](LOCALIZATION.md).
4. Add the key to `SettingsSearch.rows(of:)`.
5. Add it to the table above.

For a setting of a server, see [SERVER_SETTINGS.md](SERVER_SETTINGS.md).

## Rules to keep

- **Do not rename a saved key.** The user's choice would be lost.
- **Titles in the search and on the page need the same key.** Otherwise a result cannot scroll to its row.
- **Keep the ids of pages** (`SettingsPage.id`). Captures and search use them.

## Tests

| What | Where |
|---|---|
| Pages, search, saving | `native/Tests/MCVectorTests/Settings/` |
| Previews | `native/Tests/MCVectorTests/Settings/Previews/` |
| Closing with unsaved changes | `VERIFY-close-unsaved-settings`, see [CAPTURES.md](CAPTURES.md) |

Related: [SERVER_SETTINGS.md](SERVER_SETTINGS.md), [JAVA.md](JAVA.md), [EDITOR.md](EDITOR.md), [UPDATES.md](UPDATES.md).
