# Changelog

## v1.0.1-beta.1

### Bug Fixes
- quit without hanging when the window is closed with a running server
- close an ngrok tunnel without a server when quitting
- start imported servers from their own JAR, and recognize versions such as 26.1
- restart servers automatically after a crash
- treat `stop` typed in the console as a requested stop
- follow the settings for crash and start notifications
- apply saved server settings without reopening the app
- ask before quitting with unsaved server settings
- make the backup the assistant offers before it installs or removes a plugin
- limit server memory to 64 GB, the most a server can start with
- explain when the keychain refuses to save the ngrok token
- suggest a server name that can be used as it is
- update the library that cleans plugin descriptions, for a security advisory

## v1.0.0

The first major release of MC-Vector Native. It gathers everything from seven betas since 0.0.1.

### Features
- **AI assistant**: ask in your own words, and it looks after settings, plugins, players, backups and the server itself. By default it shows a card and waits for your approval before it changes anything, and each tool can be set to ask, always run or never run.
- **Choose your AI**: use Claude through Claude Code, ChatGPT through Codex, or Apple Intelligence. Apple Intelligence runs on your Mac with no account and no API key, and needs macOS 26 or later.
- **Conversation history**: search, pin, rename and reopen earlier conversations, each kept with its server.
- **Welcome tour**: short films of the real app, with the settings that belong to them. It needs macOS 26 or later and can be replayed from Settings > About.
- **Guided first server**: the app lights up each step, from an empty list to a running server.
- **Proxy network guide**: five moving drawings explain what a proxy is and how to set up Velocity with Paper servers.
- **Plugins**: search results tilt toward the pointer, and installed plugins show their own icons.
- **Editor**: suggestions and explanations appear on Liquid Glass cards.
- **Liquid Glass**: more buttons, switches and search fields are glass, and toolbar buttons pull toward each other and ripple into place while you rearrange them.
- **Haptics**: an optional tap on the trackpad as glass snaps and lets go. Turn it on in Settings > General.
- **Updates**: the app can look for new versions by itself, and shows what is new after a stable update.

### Bug Fixes
- The console no longer freezes when its log overflows, and keeps following the latest line.
- Servers start and stop without waiting for the plugin update check.
- Closing the window with unsaved edits asks first, and so does saving over a file that was changed elsewhere.
- Renaming a file selects its name without the extension.
- One click selects a file right away.
- A new plugin search no longer mixes in results from the previous one.
- Switching a plugin on or off keeps its row and its update status.
- Empty folders are kept when zipping.

### Opening the app for the first time
MC-Vector Native is not notarized by Apple, so macOS stops it the first time you open it.

1. Open MC-Vector Native, then close the warning.
2. Go to System Settings > Privacy & Security and scroll down to Security.
3. Click Open Anyway next to MC-Vector Native, then confirm.

You only need to do this once. The app runs on macOS 15 or later, on Apple silicon and Intel Macs.

## v0.0.2-beta.7

### Features
- light the screen's edge and tap along during the welcome tour
- show plugin icons in the installed list
- blur between Browse and Installed
- draw the editor cards in Liquid Glass

### Bug Fixes
- keep the console from freezing as its log overflows
- make a jump to the latest line keep following
- stop the suggestion list from crashing while typing
- let servers start while plugin updates are checked
- keep a plugin's row and status when it is switched
- close the editor cards under a question
- ask before closing the window with unsaved edits
- ask before overwriting a file changed elsewhere
- ignore a second restart during the Java check
- keep user rows in place as the server fills in details
- install a new server version only once
- say when matching the version to the JAR fails
- show one icon as the tour's icon ducks

## v0.0.2-beta.6

### Features
- capture the guide and beta 6 parts
- introduce new features once after a stable update (#351)
- guide new users to their first running server (#350)
- ship the native app without debug symbols (#349)
- welcome new and updating users with a tour (#348)
- explain the proxy network in five moving scenes (#347)
- polish the existing native screens (#346)
- use GlassKit 0.2.3 and FilesKit 0.1.2 (#343)
- groundwork for the welcome tour, guided setup and UI polish (#342)
- verify the rename selection in the real sheet
- capture Files and plugin search parts in the background

### Bug Fixes
- name a backup as the create sheet says (#352)
- start the core in the local URL file test

## v0.0.2-beta.5

### Bug Fixes
- resolve Node.js for Codex MCP discovery in Native (#325)

### Maintenance
- use FilesKit for the Native Files view (#335)
- update Minecraft version list (#331)

### Other Changes
- update FilesKit and GlassKit, and fix rename, file list and plugin search (#336)
- use the published GlassKit package and fix unresponsive buttons (#333)

## v0.0.2-beta.4

### Bug Fixes
- wait for Quick Look to close in the Files E2E check
- show Apple Intelligence's retried reply below the summary notice
- keep on-device thread titles in the request's language
- use the app's language for assistant durations and dates

### Maintenance
- add release-art parts for conversation history and Apple Intelligence
- let LIVE-history send its own follow-up and approve cards

## v0.0.2-beta.3

### Features
- add Apple Intelligence as an on-device assistant provider (#320)
- keep assistant conversations and reopen them (#319)
- run the assistant on macOS 15 (#318)
- UI parts capture for release art, assistant fixes (#317)

## v0.0.2-beta.2

### Features
- enable automatic Sparkle update checks (#313)
- add the AI assistant to the Native edition (#312)

## v0.0.2-beta.1

### Features
- polish GlassKit motion across the Native edition (#301)

## v0.0.1

### Features
- Introduce MC-Vector Native, a macOS SwiftUI edition backed by the shared Rust core.
- Share application data with the Tauri edition and prevent both editions from running at once.
