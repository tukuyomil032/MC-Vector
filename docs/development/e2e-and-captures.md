# E2E and captures

The debug app can be launched in a known state, either to check that it works or to photograph it.

## E2E

Run `native/scripts/e2e.sh --locale ja` to build and run the Native pass/fail suite.
Use `--no-build` after an existing debug build, or pass state IDs to run a subset:

```sh
native/scripts/e2e.sh --locale ja --no-build VERIFY-files VERIFY-editor
native/scripts/e2e.sh --locale en --all
```

The default suite runs `E2E-relaunch`, `E2E-navigate`, and every `VERIFY-*`
state except `VERIFY-real-*`. `--all` includes the real Paper states, which
require network access and a compatible Java installation. `--offline` skips
every state that reaches the internet (`NETWORK_IDS` in `e2e.sh`: the server
jar downloads of `VERIFY-create-paper`, `-vanilla` and `-cancel`, the plugin
search of `VERIFY-clicks-plugins`, and `VERIFY-real-*`) and lists them as `SKIP`. Relaunch checks
window restoration across two direct executable launches and graceful quits;
navigation checks routes and Settings; verification states emit explicit
success/failure checks for server, file, and editor operations. `VERIFY-clicks`
presses the glass buttons with mouse events sent to the app's own window; the
other states call the actions directly. None of them posts system mouse events,
so they need no Accessibility grant (only some capture states do). The app
stays behind the one you are using (`MCVECTOR_BACKGROUND=1`, see
`BackgroundRun.swift`), so you can keep working while the suite runs.
Both `e2e.sh` and `capture.sh` start a copy of the app marked `LSUIElement`
(`native/.build/app-background`), which macOS never puts in front.

Each state gets fresh fixture data. The runner requires readiness, a living
process for two seconds after readiness, and at least one successful check.
Any failed check, unknown state, readiness timeout (30 seconds, or 300 seconds
for real Paper), or early exit fails the state. A table reports each result,
elapsed seconds, and the first failure. Exit status is 1 when any state fails,
or 2 for invalid usage or when another non-capture MCVector process is running.
The runner refuses to proceed if it cannot inspect the process list.

Logs and fixture data use the same runtime directory as capture:
`~/Library/Caches/com.tukuyomi032.mcvector.capture`, overridable with
`MCVECTOR_CAPTURE_RUN_DIR=<absolute path>`. Build output stays in `native/.build`.
The runner stops its app and fixture servers after each state. Quit any normal
MCVector session before running it.

## Screenshots of the app

`native/scripts/capture.sh` launches the debug app in a known state and saves a screenshot of its window, for reviews and for checking features against the React UI reference:

```sh
native/scripts/capture.sh --fixture groups --locale ja SHELL-ROOT TOAST-stack-3
```

- States are defined in `native/Sources/MCVector/Capture/` (debug builds only).
- `--fixture` picks the server data in `native/scripts/fixtures/<name>/` (`e2e`, `groups`, `release`, or `empty`); each launch gets a fresh copy in `~/Library/Caches/com.tukuyomi032.mcvector.capture/fixtures/`, so your real data is never touched.
- Output: `native/.build/captures/<locale>/<ID>.png`. The terminal needs the Screen Recording permission.
- States that open a context menu (`*-context-menu`) post a right click, which needs the Accessibility permission for "MC-Vector Native". Without it the capture stops at once and opens that settings pane. The grant survives rebuilds only with a stable signature (see [Signing debug builds](native-build.md#signing-debug-builds)).
