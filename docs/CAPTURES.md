# E2E checks, captures and films

How the running app is checked and recorded: the same launch in a known state serves for tests, screenshots and videos. [All documents](README.md)

The debug app can start in a given state (`--capture-state <ID>`), with sample data instead of your servers. The states are in `native/Sources/MCVector/Capture/`, the scripts in `native/scripts/`. Release builds contain none of this.

- [Scripts](#scripts)
- [How a launch works](#how-a-launch-works)
- [E2E checks](#e2e-checks)
- [Screenshots](#screenshots)
- [Single parts](#single-parts)
- [Films](#films)
- [Other measurements](#other-measurements)
- [Sample data](#sample-data)
- [Adding a state](#adding-a-state)
- [Rules to keep](#rules-to-keep)

## Scripts

| Script | Result |
|---|---|
| `e2e.sh` | Passed or failed for each state |
| `capture.sh` | Screenshots of the window |
| `parts.sh` | Pictures of single parts of the interface |
| `tour-videos.sh` | Videos for the welcome tour and What's New |
| `stress.sh` | Repeats a scenario to find rare crashes |
| `blur-measure.sh` | How sharp a part of a video is over time |

## How a launch works

```mermaid
sequenceDiagram
    participant S as Script
    participant A as Debug app
    S->>S: copy sample data into a new folder
    S->>A: open with the state's ID
    A->>A: go to the state
    A-->>S: ready signal
    S->>S: check the result or take a picture
    S->>A: end it and its servers
```

- **The app stays in the background**, so you can go on working. The scripts start a copy from `native/.build/app-background` that macOS never brings to the front. `MCVECTOR_BACKGROUND=0` turns this off.
- **Data and logs** are in `~/Library/Caches/com.tukuyomi032.mcvector.capture`. `MCVECTOR_CAPTURE_RUN_DIR` changes the folder.
- **Quit MC-Vector first.** The E2E script stops with exit code 2 if another one is running.

## E2E checks

```sh
native/scripts/e2e.sh --offline
native/scripts/e2e.sh --locale ja --no-build VERIFY-files VERIFY-editor
```

| Option | Meaning |
|---|---|
| `--locale en\|ja` | Language of the app |
| `--no-build` | Uses the app that is already built |
| `--offline` | Skips states that need the internet |
| `--all` | Adds the states with a real Paper server (`VERIFY-real-…`), which need the internet and Java |
| IDs | Only these states |

A state passes if the app becomes ready in time, still runs two seconds later, and reports at least one check and no failed one. A `VERIFY-quit-` state must be gone within 10 seconds instead, without leaving a process behind. The script prints a table with times and the first failure of each state. Exit code 1 means that a state failed.

| States | What they check |
|---|---|
| `E2E-relaunch`, `E2E-navigate` | Starting twice, quitting, and all views and settings pages |
| `VERIFY-create-…`, `VERIFY-import`, `VERIFY-template`, `VERIFY-clone`, `VERIFY-rename`, `VERIFY-delete` | Managing servers |
| `VERIFY-start-stop`, `VERIFY-crash`, `VERIFY-high-cpu`, `VERIFY-console-follow` | A running server |
| `VERIFY-files`, `VERIFY-editor`, `VERIFY-changed-file` | Files and editor |
| `VERIFY-close-unsaved`, `VERIFY-close-unsaved-settings` | Questions about unsaved changes |
| `VERIFY-quit-server`, `VERIFY-quit-tunnel` | Closing the window ends the app and everything it started |
| `VERIFY-proxy-build`, `VERIFY-ngrok-toggle`, `VERIFY-ngrok-token-cancel` | Network |
| `VERIFY-clicks`, `VERIFY-clicks-plugins` | Real mouse events on glass buttons |
| `VERIFY-customize-toolbar`, `VERIFY-scroll-steady` | Toolbar, steady scrolling |
| `VERIFY-tour`, `VERIFY-tour-reduced`, `VERIFY-guide`, `VERIFY-whats-new` | Onboarding |
| `VERIFY-real-…` | The same with a real Paper server |

Most states call the app's functions directly. `VERIFY-clicks` sends mouse events to the app's own window, so no state needs the Accessibility permission.

**With a real AI:** `LIVE-assistant`, `LIVE-history` and `LIVE-tools` talk to an installed provider and use its quota. They are not part of any suite. `LIVE_…` variables choose the provider, the model and the tools. See `LiveAssistantCheck.swift` and its neighbors.

## Screenshots

```sh
native/scripts/capture.sh --fixture groups --locale ja SHELL-ROOT TOAST-stack-3
```

- **Result:** `native/.build/captures/<locale>/<ID>.png`, only the app's window. Without `--locale`, the language is English.
- **Names of states** begin with the view, such as `FILES-` or `SHELL-`. `CaptureState.swift` and its extensions have all of them.
- **Permissions:** The terminal needs Screen Recording. States that open a context menu also need Accessibility for the app. The app keeps it after a new build only with a [fixed signature](BUILD.md#signing).

## Single parts

`parts.sh` draws one card, row or button as a PNG, for release pictures and documents. Without an ID it shows a list to choose from, which needs [gum](https://github.com/charmbracelet/gum). `--list` prints the IDs, and `--all` draws everything. The result is in `native/.build/parts/<locale>/`.

## Films

```sh
native/scripts/tour-videos.sh --locale en server
native/scripts/tour-videos.sh --locale en --whats-new 1.0.0 files
```

- **Scenes** are in `native/Sources/MCVector/Capture/Film/`: `TOURFILM-…` for the welcome tour, and `NEWFILM-…` for What's New. A pointer is drawn into the picture, and only the app's windows are recorded.
- **Result:** 1520 × 940 at 60 frames per second, in `native/Resources/Tour/`, or in `native/.build/whats-new/<version>/` with `--whats-new`.
- **Needs** `ffmpeg` and the Screen Recording permission. The scene `server` starts a real Paper server and also needs Java 21, `jq` and the internet.
- **`TOUR_PRESET=ultrafast`** is enough while working on a scene.

[ONBOARDING.md](ONBOARDING.md#recording-the-videos) says where the films are used.

### Looping pictures

```sh
native/scripts/film-to-webp.sh native/Resources/Tour/files-en.mp4 docs/images/readme/en/files.webp 3.6 8.7
```

The READMEs show parts of the films as WebP pictures that play by themselves, because GitHub does not play a video from the repository. The numbers are the start and the end in seconds. The pictures are in `docs/images/readme/<locale>/`.

## Other measurements

- **`native/scripts/stress.sh <label> <runs> [KEY=VALUE …]`** repeats `STRESS-assistant-toolbar` and prints how each run ended.
- **`native/scripts/blur-measure.sh`** reads an area of a video and prints its sharpness for each frame.
- **`MCVECTOR_GLASS_LOG=<file>`** writes down the motion of glass parts.

## Sample data

| Name | Content |
|---|---|
| `e2e` | Servers for the checks. The default. |
| `groups` | Servers in groups |
| `release` | A server that looks used, for pictures and films |
| `empty` | No servers |

They are in `native/scripts/fixtures/`, and every launch gets a new copy.

**Stand-in Java:** Most states do not start Minecraft. A small script takes the place of Java, prints the usual lines, and answers `stop`, `list` and `tps`. With `crash` it ends with an error. ngrok has a stand-in too. This makes the checks fast and the same everywhere. The app gets its path in `MCVECTOR_DEBUG_JAVA`.

## Adding a state

1. Add the ID to `CaptureState` or to the extension for its view.
2. Bring the app to the state with its own functions, and wait for conditions instead of fixed times.
3. For a `VERIFY-` state, report each check with `CaptureState.check(_:_:_:)`. The E2E script finds the state by its name.
4. If it needs the internet, add it to `NETWORK_IDS` in `native/scripts/e2e.sh`.

## Rules to keep

- **Never use your own servers** for a picture. Use the sample data.
- **Look at every picture and film before publishing it**, for names and paths of your Mac too.
- **Keep the code in `#if DEBUG`.**
- **Use unit tests for logic.** E2E checks are slow and only for what needs the running app.

Related: [TESTING.md](TESTING.md), [ONBOARDING.md](ONBOARDING.md), [RELEASES.md](RELEASES.md), [BUILD.md](BUILD.md).
