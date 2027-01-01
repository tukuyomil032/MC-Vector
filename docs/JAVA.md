# Java

How MC-Vector installs Java, adds an existing one, and picks the right Java for each server. [All documents](README.md)

The work is done in `crates/mcvector-core/src/java/`. The page for it is Settings › Java (`native/Sources/MCVector/Settings/JavaPane.swift`), and each server's choice is on its Server page.

- [Entry points](#entry-points)
- [Who does what](#who-does-what)
- [Which Java a version needs](#which-java-a-version-needs)
- [Which Java a server gets](#which-java-a-server-gets)
- [Installing](#installing)
- [Adding an existing Java](#adding-an-existing-java)
- [Deleting](#deleting)
- [Allowed executables](#allowed-executables)
- [Storage](#storage)
- [Limits](#limits)
- [Rules to keep](#rules-to-keep)
- [Tests](#tests)

## Entry points

| Action | Where |
|---|---|
| Install, add or delete a Java | Settings › Java |
| Choose a server's Java | Settings of the server, Server page |
| Install the missing Java | The question when a server starts, the wizard that changes its version |

## Who does what

### Swift

| Type | File | Role |
|---|---|---|
| `JavaModel`, `JavaPane` | `native/Sources/MCVector/Settings/JavaPane.swift` | The list, the running download and the page. |
| `ServerRuntime` | `native/Sources/MCVector/Runtime/ServerRuntime.swift` | Asks before a start when no suitable Java is there. |
| `CoreClient` | `native/Sources/MCVectorCore/CoreClient+Java.swift` | The Java functions of the core. |
| `JavaInstallOperation` | `native/Sources/MCVectorCore/CoreClient+Java.swift` | A running installation: progress, result and cancel. |

### Rust

The modules are under `crates/mcvector-core/src/`.

| Module | Role |
|---|---|
| `java/mod.rs` | Install, delete, add, list. |
| `java/requirement.rs` | The Java a Minecraft version needs. |
| `java/resolution.rs` | The Java a server gets. |
| `java/adoptium.rs` | Finds the download at Eclipse Adoptium. |
| `java/extract.rs` | Unpacks the archive safely. |
| `java/install.rs` | Puts the folder in place and can undo it. |
| `java/probe.rs` | Reads version and vendor of a Java. |
| `java/registry.rs` | The saved list. |
| `java_policy.rs` | Which executables and JVM arguments may be used. |

## Which Java a version needs

`required_java` asks Mojang's version data first and remembers the answer until the app ends. Offline, or for a version that Mojang does not list, it uses a table:

| Minecraft | Java |
|---|---|
| Up to 1.16.5 | 8 |
| 1.17 | 16 |
| 1.18 to 1.20.4 | 17 |
| 1.20.5 to 1.21.11 | 21 |
| 26.1 and later | 25 |

Velocity, BungeeCord and Waterfall have no requirement, because their version is not a Minecraft version. The same goes for snapshots that Mojang does not list.

## Which Java a server gets

```mermaid
flowchart TD
    A{"The server's setting"} -- "a path" --> P[That Java]
    A -- "system" --> S["java from PATH"]
    A -- Automatic --> R{"Requirement known?"}
    R -- no --> N{"Java on PATH?"}
    N -- yes --> S
    N -- no --> L[The newest installed one]
    R -- yes --> I{"Installed with this major version or a newer one?"}
    I -- yes --> C["The lowest that fits"]
    I -- no --> Q{"Java on PATH new enough?"}
    Q -- yes --> S
    Q -- no --> M["Missing: the app asks"]
```

- **An empty setting means Automatic.** `system` stands for Java from `PATH`, and everything else is a path.
- **`JavaResolution.choice`** says what was picked and why. The settings page shows it under the menu.
- **When Java is missing**, the start question offers to install the needed version, to try Java from `PATH`, or to cancel.
- **On macOS the core asks `/usr/libexec/java_home` first.** Running `java` without an installed Java would open Apple's install prompt.
- **`javaCompatibility`** compares a server's Java with what its version needs. The wizard that changes the version uses it.

## Installing

1. The core asks Adoptium for the newest Temurin JDK of the chosen major version, for this system and processor.
2. It downloads the archive into `java/` and checks size and SHA-256 while it arrives.
3. It unpacks the archive into a hidden folder and finds the Java home in it.
4. It swaps the folder in as `java/jdk-<major>`. An older installation is kept until the list is saved, and comes back if that fails.

- **The list shows LTS versions only.** When Adoptium cannot be reached, it shows 25, 21, 17 and 8 and says that it is offline.
- **A package without a checksum or a size is not offered.**
- **The archive is not trusted.** Only relative names are allowed, links are refused, and only the execute permission is taken over.
- **Progress** has four phases: download, verify, extract and install.
- **Cancel** works until the swap. Nothing stays behind.
- **Installing the same version again** replaces it with the newest build.

## Adding an existing Java

`addCustomJava` takes an executable or a Java home.

- **The executable must be in an allowed place**, see below. Then the core runs `java -version` and reads version and vendor from the answer.
- **One entry per major version.** A Java the user added earlier is replaced. One that MC-Vector installed stays, and the call fails with `java.duplicate`.

## Deleting

- **An installed Java** is moved aside, removed from the list and then deleted. An entry whose folder is already gone can be deleted too.
- **An added Java** is only removed from the list. Its files are not touched.
- **A Java that a running server uses** cannot be deleted or replaced (`java.in_use`).

## Allowed executables

A server may only start a Java from one of these places:

- below `java/` in the data folder,
- `java` from `PATH`,
- `/Library/Java/JavaVirtualMachines`, `/usr/lib/jvm`, `/usr/bin/java`, Homebrew's folders, and on Windows `C:/Program Files/Java` and `C:/Program Files/Eclipse Adoptium`.

The same file lists the JVM arguments that are allowed. [SERVERS.md](SERVERS.md#starting) describes them.

## Storage

Paths are relative to the data folder.

| Path | Content |
|---|---|
| `java/jdk-<major>/` | One installed Java per major version |
| `config.json`, key `javaVersions` | The list: `version`, `path`, `name`, and `isCustom` for added ones |
| `server-registry.sqlite3` | The choice of each server |

Both editions share the list and the folder. A list that cannot be read is an error (`java.registry_invalid`) and is never overwritten.

## Limits

| What | Value | Constant |
|---|---|---|
| Download | 512 MB | `MAX_JAVA_ARCHIVE_BYTES` |
| Unpacked | 100,000 entries, 8 GB, 32 levels, ratio 100 | `java/extract.rs` |
| Answer of `java -version` | 10 seconds | `PROBE_TIMEOUT` |
| Answer of Mojang | 10 seconds, 4 MB | `MOJANG_TIMEOUT`, `MAX_MOJANG_BYTES` |

## Rules to keep

- **Hold the global Java lock for every change.** Two installations at once would use the same folder.
- **Find out the requirement before taking that lock.** It may need the network, and other servers would wait for it.
- **Save the Java home as the path of an installed runtime**, and the picked path for an added one. That is the value a server's setting holds.
- **List without starting a process.** The list reads each `release` file, so opening the page stays fast.
- **Check that the list can be saved before downloading.** Otherwise a large download would be thrown away at the end.
- **Update the table when a new Minecraft version needs another Java.** It is what offline users get.

## Tests

| What | Where |
|---|---|
| The page's list, progress and messages | `native/Tests/MCVectorTests/Settings/JavaPaneTests.swift` |
| The question before a start | `native/Tests/MCVectorTests/Runtime/` |
| Install, delete, add, choose | `crates/mcvector-core/src/java/tests.rs` and the modules next to it |
| Allowed executables and arguments | `crates/mcvector-core/src/java_policy.rs` |

Run them with `cargo test -p mcvector-core java`. They use a local server instead of Adoptium and Mojang.

Related: [SERVERS.md](SERVERS.md), [SERVER_SETTINGS.md](SERVER_SETTINGS.md), [CORE.md](CORE.md).
