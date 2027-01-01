# Tests and CI

## Unit tests

Inside `native/`, tests mirror `Sources/` by path and name: `Sources/<Module>/<path>/Foo.swift` is tested in `Tests/<Module>Tests/<path>/FooTests.swift` (`Foo+Bar.swift` → `Foo+BarTests.swift`), one suite per file named after the type. Helpers live in `Tests/<Module>Tests/Support/`.

- Every change ships its tests in the same commit. `TestLayoutTests` fails when a source file has no mirrored test file and no line in `Tests/untested-sources.txt`, which lists the few pure-drawing views with the reason they have none (and fails again when a listed file gains tests or is gone).
- Decisions inside a SwiftUI view (enabling, which item shows, sizes, text) live in a static function or a `…Rules` enum next to the view, so they are tested without a view tree. What the window looks like and how it reacts to real clicks is covered by `native/scripts/e2e.sh` and the capture runner, not by unit tests.
- Code that calls the Rust core is tested against the real core: `Support/TestCore.swift` starts it once per test process on `native/.build/test-data/run-<pid>` with fixture servers. Tests that change files work in their own `TestCore.workspace(_:)`; tests that add servers use `ServerClone` and clean up. Suites that share app-wide state (UserDefaults keys, the server list) are `.serialized`, and tests never assert on counts other suites can change.
- Nothing reaches the network. Plugin search and install, Java and server jar downloads and release lists are tested in the Rust core against a local HTTP server, not from Swift.
- All test targets run in one process (`MCVectorPackageTests`), so a `MCVectorCoreTests` test must not assume the core is stopped.

Run everything with `native/test.sh`, or one area with `native/test.sh --filter <SuiteName>`.

## CI

- `.github/workflows/ci-native.yml` runs on changes to `native/`, the shared crates, or the strings and version sources. It has three jobs: Lint & Format (Xcode's `swift-format`, SwiftLint, `cargo fmt`), Build Check & Test (`native/build.sh` and `native/test.sh` on macOS 26), and the same build with the Swift tests on macOS 15.
- `.github/workflows/ci-e2e-native.yml` runs `native/scripts/e2e.sh --offline` on macOS 26 (pull requests, `main`, or by hand). See [E2E and captures](e2e-and-captures.md).
- `.github/workflows/ci.yml` and `e2e.yml` check the Tauri edition and the shared crates.

The Native jobs use Xcode 26.3. Their builds are signed ad-hoc (see [Signing debug builds](native-build.md#signing-debug-builds)). `build.sh` and `test.sh` run with `VERBOSE=1`, so every tool's output is in the job log. A failed E2E state prints the last 40 lines of its app log (locally too); the full logs of every state are uploaded as the `native-e2e-logs` artifact.
