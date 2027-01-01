# Changelog

## v1.0.0

### Features
- What's New for 1.0.0 (#357)
- light the screen's edge and tap along during the welcome tour (#355)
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
- add Apple Intelligence as an on-device assistant provider (#320)
- keep assistant conversations and reopen them (#319)
- run the assistant on macOS 15 (#318)
- UI parts capture for release art, assistant fixes (#317)
- enable automatic Sparkle update checks (#313)
- add the AI assistant to the Native edition (#312)
- polish GlassKit motion across the Native edition (#301)

### Bug Fixes
- keep Apple Intelligence from changing the server when asked a question (#359)
- select a file as soon as it is clicked (#358)
- last fixes before native 0.0.2 (#354)
- name a backup as the create sheet says (#352)
- start the core in the local URL file test
- resolve Node.js for Codex MCP discovery in Native (#325)
- wait for Quick Look to close in the Files E2E check
- show Apple Intelligence's retried reply below the summary notice
- keep on-device thread titles in the request's language
- use the app's language for assistant durations and dates

### Maintenance
- prepare swift release native-v0.0.2-beta.7 (#356)
- prepare swift release native-v0.0.2-beta.6 (#353)
- prepare swift release native-v0.0.2-beta.5 (#337)
- use FilesKit for the Native Files view (#335)
- update Minecraft version list (#331)
- prepare swift release native-v0.0.2-beta.4 (#324)
- add release-art parts for conversation history and Apple Intelligence
- let LIVE-history send its own follow-up and approve cards
- prepare swift release native-v0.0.2-beta.3 (#322)
- prepare swift release native-v0.0.2-beta.2 (#314)
- prepare swift release native-v0.0.2-beta.1 (#303)

### Other Changes
- update FilesKit and GlassKit, and fix rename, file list and plugin search (#336)
- use the published GlassKit package and fix unresponsive buttons (#333)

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
