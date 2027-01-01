# Testing

How MC-Vector is tested: unit tests, checks of generated files, and what runs in CI. [All documents](README.md)

Unit tests cover the logic, and [CAPTURES.md](CAPTURES.md) covers the running app. This document is about the Native edition and the shared core. The tests of the Tauri edition are in [TAURI.md](TAURI.md#tests).

- [Running the tests](#running-the-tests)
- [Where tests are](#where-tests-are)
- [Writing a test](#writing-a-test)
- [Helpers](#helpers)
- [Rust tests](#rust-tests)
- [CI](#ci)
- [Rules to keep](#rules-to-keep)

## Running the tests

`native/test.sh` runs five parts and ends with a table. Every part runs, even if one before it fails.

| Part | Alone | Checks |
|---|---|---|
| Rust | `--rust-only` | `mcvector-core` and `mcvector-ffi` |
| Swift | `--swift-only` | All modules in `native/Sources/` |
| Bindings | `--check-bindings` | The generated Swift code is up to date |
| Strings | `--check-strings` | The string catalog is up to date |
| Versions | `--check-versions` | The list of Minecraft versions is up to date |

`--filter <pattern>` runs only the Swift tests whose name fits, for example `native/test.sh --swift-only --filter EditorDocumentTests`. The exit code is 0 if all passed, 1 if something failed, and 2 for a wrong option.

## Where tests are

Tests have the same path and name as the file they test:

```
native/Sources/MCVector/Files/EditorDocument.swift
native/Tests/MCVectorTests/Files/EditorDocumentTests.swift
```

- `Foo+Bar.swift` is tested in `Foo+BarTests.swift`.
- Each file has one suite, named after the type.
- `TestLayoutTests` fails if a source file has no test file. The few exceptions, such as views that only draw, are listed with a reason in `native/Tests/untested-sources.txt`.

## Writing a test

- **Put decisions outside the view.** Which item shows, when a button is enabled, and the words on it belong in a static function or a `…Rules` type beside the view. They can then be tested without a window.
- **Test against the real core.** `TestCore` starts it once for all tests, on a folder in `native/.build/test-data/`.
- **Use your own folder.** Tests that change files work in `TestCore.workspace(_:)`. Tests that add servers use `ServerClone`, which cleans up.
- **Use `.serialized`** for suites that change something all tests share, such as `UserDefaults` or the list of servers.
- **Do not count things that other tests can change**, such as the number of servers.
- **Do not use the network.** Downloads are tested in Rust against a local HTTP server.

## Helpers

They are in `native/Tests/MCVectorTests/Support/`.

| Helper | Use |
|---|---|
| `TestCore` | The running core with sample servers |
| `ServerClone` | A server for one test |
| `TestDirectory` | Temporary folders and the paths of the repository |
| `StringCatalog` | The texts, to check that keys exist |
| `FeedbackDriver` | Answers alerts and prompts |
| `ShortcutScan` | Finds keyboard shortcuts in the code |
| `TestPasteboard` | Checks copying without reading or changing the user's clipboard |
| `Fixtures.swift` | Sample values |

## Rust tests

They are in the same file as the code, in a `tests` module. Downloads and sites are replaced with a local server, and processes with small scripts.

```sh
cargo test -p mcvector-core backups
```

## CI

| Workflow | Runs for | What it does |
|---|---|---|
| `ci-native.yml` | `native/`, `crates/`, texts, versions | Format and lint, build and all tests on macOS 26, build and Swift tests on macOS 15 |
| `ci-e2e-native.yml` | The same kind of changes, or by hand | `native/scripts/e2e.sh --offline` on macOS 26 |
| `ci.yml`, `e2e.yml` | The Tauri edition and `crates/` | Checks, tests and E2E |
| `codeql.yml` | Pushes, pull requests, a schedule | Security analysis |
| `check-docs.yml` | Every push | Checks these documents |
| `docs.yml` | The website | Builds and publishes it |
| `update-versions.yml` | Every day | Opens a pull request when Minecraft has new versions |
| `prepare-release.yml`, `release.yml`, `retry-release.yml` | Releases | See [RELEASES.md](RELEASES.md) |

The Native jobs use Xcode 26.3 and sign ad-hoc. Their log has the output of every tool. If an E2E check fails, its log is in the artifact `native-e2e-logs`.

## Rules to keep

- **Every change brings its tests in the same commit.**
- **All Swift tests run in one process.** A test must not assume that the core is not running.
- **Tests never read or change your real data.**
- **Reproduce a bug in a test first**, then fix it.

Related: [CAPTURES.md](CAPTURES.md), [DEVELOPMENT.md](DEVELOPMENT.md), [BUILD.md](BUILD.md).
