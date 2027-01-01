# Network

How MC-Vector prepares servers for a proxy and makes a server reachable from the internet with ngrok. [All documents](README.md)

The proxy code is in `native/Sources/MCVector/Proxy/` and `crates/mcvector-core/src/proxy_network.rs`. The ngrok code is in `native/Sources/MCVector/Ngrok/` and `crates/mcvector-core/src/ngrok/`. Both guides are in `native/Sources/MCVector/Guides/`.

- [Entry points](#entry-points)
- [Who does what](#who-does-what)
- [Proxy network](#proxy-network)
- [The proxy guide](#the-proxy-guide)
- [ngrok](#ngrok)
- [Storage](#storage)
- [Limits](#limits)
- [Rules to keep](#rules-to-keep)
- [Tests](#tests)

## Entry points

| Action | Where |
|---|---|
| Build a proxy network | Proxy Network in the sidebar or command palette |
| Open the proxy guide | Proxy Network view |
| Turn the ngrok tunnel on or off | Public Access page of the server settings |
| Copy the public address | Public Access page, console header |
| Open the ngrok guide | Public Access page |

## Who does what

| Type | File | Role |
|---|---|---|
| `ProxyModel` | `native/Sources/MCVector/Proxy/ProxyModel.swift` | Chosen software, port and servers, and the planned ports. |
| `ProxyView` | `native/Sources/MCVector/Proxy/ProxyView.swift` | The network as a picture. |
| `configure_proxy_network` | `crates/mcvector-core/src/proxy_network.rs` | Changes all chosen servers together. |
| `ProxyHelpView` | `native/Sources/MCVector/Guides/ProxyGuideView.swift` | The animated guide. |
| `GuideView`, `Guide` | `native/Sources/MCVector/Guides/` | The ngrok guide and its content. |
| `NgrokModel` | `native/Sources/MCVector/Ngrok/NgrokModel.swift` | The state of the tunnel, shared by the console and the settings. |
| `CoreNgrokService` | `native/Sources/MCVector/Ngrok/CoreNgrokService.swift` | Connects the model to the core. |
| `NgrokRuntime` | `crates/mcvector-core/src/ngrok/mod.rs` | Runs the one tunnel. |
| `download.rs`, `process.rs`, `token.rs` | `crates/mcvector-core/src/ngrok/` | The program, its output, and the token. |

## Proxy network

A proxy such as Velocity is one entrance for several servers. MC-Vector prepares the servers behind it. The proxy's own files are set up by the user with the guide.

"Build Network" changes two keys in the `server.properties` of every chosen server:

| Key | Value |
|---|---|
| `server-port` | 25566 for the first, then one higher each. The port of the proxy is skipped. |
| `online-mode` | `false`, because the proxy checks the accounts |

```mermaid
flowchart TD
    A[Chosen servers] --> B[Lock all of them]
    B --> C[Write the new files next to the old ones]
    C --> D{All written?}
    D -- no --> E[Remove the new files]
    D -- yes --> F[Swap all files]
    F --> G[Save the new ports in the registry]
    G -- error --> H[Put all old files back]
    G --> I[Done]
```

- **All or nothing.** If one server fails, none of them is changed.
- **The view shows the new ports before building.** `ProxyModel.plannedPorts` follows the same rule as the core.
- **Proxies cannot be chosen**, and neither can servers with "proxy" in their name.
- **Fewer than two servers** is possible, but the question says so.
- **The changes apply at the next start** of each server.
- **Nobody should reach these servers directly.** With `online-mode=false` they do not check accounts, which is why the guide protects them in its own step.

## The proxy guide

Five scenes explain the setup with one drawing: overview, entrance, connect, protect, join.

- **`ProxyGuideTimeline` is a pure function of time.** Playing, scrubbing, still pictures and tests therefore show the same.
- **`ProxyGuidePlayback`** knows the scene and the moment it started. The position follows from the clock, so dropped frames do not delay it.
- **`ProxyGuideScene.page`** has the texts, files and links. `lineStarts` says when the drawing reaches each line.
- **Links** may only open the hosts in `Guide.allowedHosts`.

## ngrok

ngrok gives a server a public address without changes to the router. MC-Vector downloads the program and runs one tunnel at a time.

```mermaid
stateDiagram-v2
    [*] --> stopped
    stopped --> downloading: first start
    stopped --> connecting: start
    downloading --> connecting
    downloading --> stopped: failed
    connecting --> connected: address received
    connecting --> error
    connected --> error
    connected --> stopping: stop
    connecting --> stopping: stop
    stopping --> stopped
    error --> connecting: start again
```

- **A token is needed.** Without a saved one, switching on opens a sheet for it. "Save and Connect" saves it and starts.
- **The token is in the login keychain.** The app can ask whether one exists, and only the core reads it. It reaches ngrok as an environment variable, not as an argument that other programs could see.
- **The program** is downloaded from ngrok's distributor at the first start. Its SHA-256 is checked, and it is saved in the data folder.
- **The address** comes from ngrok's log. The view shows it without `tcp://`, because players enter it like that.
- **The tunnel is independent of the server.** It can be on before the server starts, and it stays on when the server stops.
- **Starting it for another server** replaces the running tunnel.
- **A stop that is not confirmed** stays "stopping". It is never shown as stopped.
- **The log** keeps the newest 200 lines. The core removes the token from every line.

## Storage

| Where | Content |
|---|---|
| `server.properties` of each server | Port and `online-mode` after building a network |
| `ngrok/` in the data folder | The ngrok program |
| Login keychain | The ngrok token |

The chosen servers and the proxy port are not saved.

## Limits

| What | Value | Constant |
|---|---|---|
| First port behind the proxy | 25566 | `BACKEND_PORT_START` |
| Suggested port of the proxy | 25577 | `ProxyModel.defaultPort` |
| Tunnels at once | 1 | `NgrokRuntime` |
| Waiting for ngrok to stop | 6 seconds | `STOP_TIMEOUT` |
| Log lines | 200 | `LOG_LINE_LIMIT` |
| Token | 4,096 characters | `secret_store.rs` |

## Rules to keep

- **Keep the port rule the same in Swift and Rust.** The preview would otherwise promise other ports than the core sets.
- **Never show or log the token.** The core replaces it in all output before anyone else sees a line.
- **Tell "no token" and "no access" apart.** Asking for a new token does not help when the keychain refuses access.
- **Take the state from the core's events.** The model only guesses while a start or stop is on its way.
- **Times and drawing of the guide belong together.** `ProxyGuideTimelineTests` checks that each line has its moment.

## Tests

| What | Where |
|---|---|
| Choice, ports and questions | `native/Tests/MCVectorTests/Proxy/` |
| Guides and their timeline | `native/Tests/MCVectorTests/Guides/` |
| Tunnel states and the token sheet | `native/Tests/MCVectorTests/Ngrok/` |
| Changing several servers, rollback | `crates/mcvector-core/src/proxy_network.rs` |
| Running ngrok, with a stand-in script | `crates/mcvector-core/src/ngrok/tests.rs` |
| In the running app | `VERIFY-proxy-build`, `VERIFY-ngrok-toggle`, `VERIFY-ngrok-token-cancel` |

Run one group with `native/test.sh --swift-only --filter Ngrok`, or `cargo test -p mcvector-core proxy_network`.

Related: [SERVERS.md](SERVERS.md), [SERVER_SETTINGS.md](SERVER_SETTINGS.md), [CORE.md](CORE.md).
