# AI assistant

How the AI assistant works: who answers, how it reaches a server, and how the user keeps control. [All documents](README.md)

The user asks in their own words, and the assistant reads or changes the selected server with the tools listed below. Every change can be made to need an approval first. The code is split into four modules under `native/Sources/`.

- [Entry points](#entry-points)
- [Who does what](#who-does-what)
- [Providers](#providers)
- [A conversation](#a-conversation)
- [Tools](#tools)
- [Permissions and approval](#permissions-and-approval)
- [Undoing](#undoing)
- [The on-device model](#the-on-device-model)
- [History](#history)
- [Relation to Droppy Code](#relation-to-droppy-code)
- [Storage](#storage)
- [Limits](#limits)
- [Rules to keep](#rules-to-keep)
- [Tests](#tests)

## Entry points

| Action | Where |
|---|---|
| Open and close the assistant | Sparkles button in the toolbar |
| Move it between the panel and its own window | Button in the assistant's own toolbar |
| New conversation, history | Buttons in the assistant's toolbar, sidebar of its window |
| Providers, models, tool permissions | Settings › AI Assistant |

Without a server, the assistant offers to create one.

## Who does what

| Module | Role |
|---|---|
| `AIAssistantCore` | Providers, the conversation at runtime, settings and approvals. Knows nothing about Minecraft. |
| `AIAssistantUI` | The chat: messages, composer, approval cards, differences, settings pages. |
| `MCPKit` | A small server for the Model Context Protocol, on this Mac only. |
| `MCVectorAssistant` | MC-Vector's tools, their previews, and where conversations are saved. |

| Type | File | Role |
|---|---|---|
| `AssistantPresentation` | `MCVector/Assistant/AssistantPresentation.swift` | Whether the assistant is open, and where. |
| `AssistantSessions` | `MCVector/Assistant/AssistantSessions.swift` | The open conversations of each server. |
| `AssistantSessionFactory` | `MCVectorAssistant/Session/AssistantSessionFactory.swift` | Starts a conversation with its tool server. |
| `RuntimeServerControl` | `MCVector/Assistant/RuntimeServerControl.swift` | Starts and stops the server through `ServerRuntime`. |
| `MCVectorTools` | `MCVectorAssistant/Tools/MCVectorTools.swift` | The tools. |
| `MCVectorPreviewProvider` | `MCVectorAssistant/Preview/MCVectorPreviewProvider.swift` | What an approval card shows. |
| `ConversationStore` | `MCVectorAssistant/ConversationStore.swift` | Files of the conversations. |
| `ChatRuntime` | `AIAssistantCore/Runtime/ChatRuntime.swift` | One conversation: messages, running turn, approvals. |
| `ProviderRegistry` | `AIAssistantCore/Providers/ProviderRegistry.swift` | Finds the providers and their models. |

## Providers

| Provider | How it runs | What the user needs |
|---|---|---|
| Claude | The `claude` program (`ClaudeSession`) | Claude Code, signed in with `claude auth login` |
| Codex | `codex app-server` (`CodexSession`) | Codex, signed in with `codex login` |
| Apple Intelligence | In the app (`FoundationModelsSession`) | macOS 26 and a Mac with Apple Intelligence turned on |

- **MC-Vector has no account and no API key of its own.** It starts the user's own program, which uses the user's own sign-in.
- **The programs are found** through a path in the settings, the login shell, and the usual folders of their installers.
- **Model lists come from the programs.** The last list is saved, so the picker is filled right after launch.
- **A provider can be switched off.** One that a later version adds starts switched on.
- **The model can be changed within a conversation.**

## A conversation

```mermaid
sequenceDiagram
    participant U as User
    participant R as ChatRuntime
    participant P as Claude or Codex
    participant T as MCPServer
    participant C as Rust core

    U->>R: message
    R->>P: message and instructions
    P->>T: tool call
    P->>R: may this tool run?
    R->>U: approval card with a preview
    U->>R: approve
    R->>P: yes
    T->>C: the same functions as the app
    C-->>T: result
    T-->>P: result as text
    P-->>R: answer, a few words at a time
    R-->>U: answer
```

- **One conversation belongs to one server.** `ServerBinding` holds it, and the tools have no way to name another.
- **After `create_server`** the conversation moves to the new server and goes on with it.
- **Each conversation has its own tool server.** `MCPServer` listens on `127.0.0.1` with a random port and needs a token that only this conversation has.
- **The program's own tools are off.** It can neither run commands nor read files of the Mac, and it does not load other tool servers of the user.
- **Its working folder is the conversation folder**, never the server folder.
- **Tools use the same functions as the app.** Starting a server therefore asks the same questions about the EULA and Java, and all locks and checks of the core apply.
- **After a change to files**, open views of the server read them again.

## Tools

`MCVectorTools.toolNames` has the order, and `MCVectorToolCatalog` the groups for the settings. `create_server` is offered only while the conversation has no server.

<!-- generated:assistant-tools -->
| Tool | What it does | Permission at first |
|---|---|---|
| `get_server_properties` | Read the server's server.properties as key/value pairs. | Automatic |
| `update_server_properties` | Change server.properties values. Keys that do not exist yet are added. The server must be restarted for changes to apply. | Ask |
| `read_config_file` | Read a text configuration file inside the server folder (for example bukkit.yml or plugins/Essentials/config.yml). | Automatic |
| `write_config_file` | Replace a text configuration file inside the server folder with new contents, creating it when it does not exist. Read the file first and send the whole new text. | Ask |
| `search_plugins` | Search Modrinth, Hangar and SpigotMC for plugins or mods that fit this server's software and Minecraft version. Pass an id from the results to install_plugin. | Automatic |
| `list_plugins` | List the plugins or mods installed on the server. | Automatic |
| `install_plugin` | Install a plugin or mod from search_plugins results, with its required dependencies. Installs the newest version that fits the server. The server must be restarted to load it. | Ask |
| `remove_plugin` | Remove an installed plugin or mod by its file name (see list_plugins). Its configuration folder is kept. The server must be stopped. | Ask every time |
| `get_server_status` | Check whether the server is running, and how many players are online. | Automatic |
| `start_server` | Start the server. Asks for the EULA or a Java runtime when they are missing. | Ask |
| `stop_server` | Stop the server. Connected players are disconnected. | Ask every time |
| `restart_server` | Restart the server. Connected players are disconnected. | Ask |
| `send_command` | Send one command to the running server's console, without the leading slash (for example "say hello" or "whitelist add Steve"). | Ask |
| `read_recent_logs` | Read the newest lines of the server console (up to 500). | Automatic |
| `list_players` | List the server's whitelist, operators, banned players and banned IPs. | Automatic |
| `update_player_list` | Add or remove a player name or IP from whitelist, ops, banned_players or banned_ips; list, action and value select the change. | Ask |
| `list_backups` | List the server's available backups, including their names and restore details. | Automatic |
| `create_backup` | Create a backup of the conversation's server; name is an optional backup name. | Ask |
| `restore_backup` | Restore the named backup to the conversation's server; name must match an available backup. | Ask every time |
| `get_server_settings` | Return the conversation server's registered settings, including software, version, memory and port. | Automatic |
| `update_server_settings` | Change registered settings with changes keyed by memory_mb, port, java_path, jvm_args, auto_restart_on_crash, max_auto_restarts, auto_restart_delay_sec, auto_backup_enabled, auto_backup_interval_min, notify_on_crash, notify_on_start, notify_on_high_cpu or notify_high_cpu_threshold; use upgrade_server for software or version changes. | Ask |
| `list_server_versions` | List the current server version and available upgrade candidates; software optionally selects a server software. | Automatic |
| `upgrade_server` | Upgrade the server to an optional target software and version; omitted values keep the current software or select the latest version. | Ask every time |
| `list_plugin_versions` | List available versions for a plugin project ID, with compatibility information for this server. | Automatic |
| `update_plugins` | Update installed plugins that have a newer compatible version available. | Ask |
| `toggle_plugin` | Enable or disable an installed plugin by its file_name jar name. | Ask |
| `list_files` | List files and directories under the server folder; path is relative to that folder and an empty path selects its root. | Automatic |
| `create_file_entry` | Create a file or directory; parent is a relative directory, name is the new entry name, and directory selects its type. | Ask |
| `move_files` | Move one or more relative file paths in entries into the relative destination directory. | Ask |
| `rename_file` | Rename the relative file or directory at path to new_name within its parent directory. | Ask |
| `trash_files` | Move the relative file or directory paths in entries to the system trash. | Ask every time |
| `clone_server` | Clone the conversation's server under the supplied new name and return the created server details. | Ask |
| `delete_server` | Delete the conversation's server and its managed files. | Never |
| `create_server` | Create a new Minecraft server and download its jar. Use this only when no server exists for the conversation yet. | Ask |
<!-- /generated -->

## Permissions and approval

Each tool has one of four permissions. The user can change them in Settings › AI Assistant › Permissions.

| Permission | Code | Meaning |
|---|---|---|
| Automatic | `auto` | Runs without asking. At first only for tools that read. |
| Ask | `approve` | Shows a card. |
| Ask every time | `alwaysConfirm` | Shows a card that has no "always allow". |
| Never | `forbidden` | Is refused and not offered. |

- **The card shows the real effect.** `MCVectorPreviewProvider` reads the current state and compares it with the result: differences of a file, old and new values, the versions of a plugin, the size of files, or the number of players online.
- **Preparing a preview changes nothing.** For a plugin or a version, the core only makes a plan.
- **If no preview can be made**, the card shows the name of the tool and its arguments.
- **An approval waits for its preview**, because an upgrade runs the plan that was made for it.
- **The user can choose on the card**, for example another version of a plugin. `ApprovalChoiceStore` hands this choice to the tool, once and only for this call.
- **Restoring a backup and changing the version** make a new backup first, unless the user unticks it.
- **Installing or removing a plugin** does the same when the card's box is ticked. If the backup fails, the plugins stay as they are.

## Undoing

- **Messages:** Editing an earlier message removes it and everything after it, and the conversation goes on from there. Cancelling a running answer with an empty field brings the message back for editing.
- **The server:** Changes stay when messages are removed. Files moved by `trash_files` are in the Trash, and a backup brings back the rest.

## The on-device model

Apple Intelligence runs on the Mac and needs no program. It is much smaller, so it gets less to work with.

- **Nine tools:** status, logs, players, plugins, backups, start, stop, restart and create a backup (`MCVectorOnDeviceToolCatalog`).
- **At most three tool calls per answer**, and only the last 40 lines or 2,000 characters of a log.
- **A question never changes the server.** `OnDeviceQuestion` decides whether a message only asks for something. If the model still wants to change something, the answer is made again with the reading tools only. A small model read "The server is stopped." and then called `stop_server`.
- **When its memory is full**, the session is rebuilt from a short version of the history.
- **No images, models or effort** can be chosen.

## History

- **Conversations are kept per server**, newest first, and grouped by time with pinned ones on top.
- **The search looks into the full text** of all messages.
- **A conversation is saved after its first message.** Opening the assistant alone leaves nothing behind.
- **Up to four conversations of a server stay open.** Older ones without work are closed and opened again when they are selected.
- **If the provider no longer knows a conversation**, `ContextRebuilder` sends a summary of at most 12,000 characters. It marks tools that already ran, so that they are not run again.
- **The title** is written by the provider after the first answer.

## Relation to Droppy Code

`AIAssistantCore` and `AIAssistantUI` are a modified copy of Droppy Code 1.7.4, which itself began from T3 Code. They are under the AGPL 3.0 with the additional terms in the `LICENSE` file of each folder.

- **Removed:** everything for programming, such as Git, the terminal, sub-agents and projects, and other providers.
- **Added:** the tool server per conversation, permissions, previews of server changes, the on-device model, and both languages.
- **Every copied file** names its origin and what was changed at its top. `NOTICE.md` has the summary.
- **Droppy's names and marks** may be used only to name the origin.

## Storage

| Where | Content |
|---|---|
| `assistant/<server id>/` in the data folder | Conversations of a server, with messages and settings |
| `assistant/unbound/` in the data folder | Conversations without a server |
| `UserDefaults`, keys with `assistant.` | Settings, permissions, chosen models. See [SETTINGS.md](SETTINGS.md#saved-keys). |

## Limits

| What | Value | Constant |
|---|---|---|
| Models in the picker | 15 | `modelListLimit` |
| Text that `read_config_file` returns | 100,000 characters | `readLimit` |
| Console lines per call | 500 | `read_recent_logs` |
| Console command | 1,000 characters | `normalizedCommand` |
| Open conversations per server | 4 | `AssistantSessions` |

## Rules to keep

- **Every new tool needs four things:** an entry in `toolNames`, a group in `MCVectorToolCatalog`, a default in `ToolPermission.defaultPermission`, and a title in both languages. A tool without a default is forbidden.
- **A tool that changes something needs a preview** that shows the effect, not only the arguments.
- **Keep the provider modules free of MC-Vector.** They get tools, previews and texts through protocols.
- **Return short text from tools.** The model reads all of it, and its memory is limited.
- **Return errors as text that helps the model**, such as the names that would have worked.
- **Never write a token into a file that stays or an argument.** Codex gets it as an environment variable, Claude in a private file that is deleted afterwards.
- **Open and close the panel without an animation** (`AssistantPresentation.snapping`). Its toolbar items join the window's toolbar, and AppKit stopped the app when that happened during an animation.
- **Keep the headers and notices** when changing a file of the two copied modules, and describe the change in its header.

## Tests

| What | Where |
|---|---|
| Providers, runtime, approvals | `native/Tests/AIAssistantCoreTests/` |
| Chat and settings pages | `native/Tests/AIAssistantUITests/` |
| Tool server | `native/Tests/MCPKitTests/` |
| Tools, previews, store | `native/Tests/MCVectorAssistantTests/` |
| Panel, window and sessions | `native/Tests/MCVectorTests/Assistant/` |
| With a real provider | `LIVE-assistant`, `LIVE-history`, `LIVE-tools`, see [CAPTURES.md](CAPTURES.md) |

Run one module with `native/test.sh --swift-only --filter MCVectorAssistantTests`. The tests start no provider.

Related: [SERVERS.md](SERVERS.md), [PLUGINS.md](PLUGINS.md), [SETTINGS.md](SETTINGS.md), [STRUCTURE.md](STRUCTURE.md).
