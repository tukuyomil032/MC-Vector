# Setting up

MC-Vector has two editions in one repository. Pick the one you want to change; they share the Rust code in `crates/`.

```sh
git clone https://github.com/tukuyomil032/MC-Vector.git
cd MC-Vector
```

## Native edition (macOS, SwiftUI)

Needs macOS 15, Xcode 26 and Rust. Everything else is in [Building the Native app](native-build.md).

```sh
native/run.sh     # builds and opens the debug app
native/test.sh    # Rust and Swift tests, and the drift checks
```

## Tauri edition (React and Rust)

Needs Node.js 20.19+ or 22.12+ (22 recommended), Bun 1.4.2, Rust 1.77.2 or later, and [Tauri's prerequisites](https://tauri.app/start/prerequisites/). [just](https://github.com/casey/just) is optional.

```sh
bun install
bun run tauri:dev
```

Debug builds of both editions keep their data apart from the released app, in `com.tukuyomi032.mcvector.debug`, so your real servers are never touched.

### Working in the browser

`bun run dev` serves only the interface at `https://mc-vector.localhost` through portless. Run `just setup` once before: it installs the dependencies, runs the checks, adds a local certificate and adds `mc-vector.localhost` to the hosts file. The last two steps ask for an administrator password. Without them, use `bun run dev:plain` and `http://localhost:5173`.

### Commands

| To | Run | With just |
| --- | --- | --- |
| Start the app | `bun run tauri:dev` | `just dev-app` |
| Start the interface in a browser | `bun run dev` | `just dev-web` |
| Check lint and format | `bun run check` | `just check` |
| Fix lint and format | `bun run check:fix` | |
| Check Rust formatting | `bun run rustfmt:check` | `just rustfmt-check` |
| Run every check above | | `just check-all` |
| Run the tests | `bun run test`, then `cargo test` in `src-tauri/` | `just test` |
| Build the interface | `bun run build` | `just build` |
| Build the app | `bun run tauri:build` | `just tauri-build` |
| Build the packaged debug app | `bun run tauri:build:debug` | |
| Update the list of Minecraft versions | | `just update-minecraft-versions` |
| Install the recommended VS Code extensions | `bun run install:extensions` | `just install-extensions` |
| Delete build output | `bun run clean:artifacts` | `just clean` |
| Prepare a release | `bun run release` | `just release` |

Built apps are in `src-tauri/target/release/bundle/`: `.app` and `.dmg` on macOS, an `.exe` installer on Windows.

## The website

The [documentation site](https://mc-vector-docs.vercel.app/) is in `web/` (Astro and Starlight):

```sh
bun run --filter @mc-vector/docs dev
```

`web/CLAUDE.md` has its rules. A push to `main` deploys it.
