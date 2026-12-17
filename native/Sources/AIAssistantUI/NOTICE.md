# AIAssistantKit notice

Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app

This directory is a **modified version** of Droppy Code v1.7.4
(https://gitlab.com/droppyformac1/droppy-code, tag `v1.7.4`). It is not the original
Droppy Code and is not made by, endorsed by, or affiliated with Droppy or Jordy Spruit.
The names "Droppy" and "Droppy Code" and the Droppy marks are not used for this work
except in this attribution.

License: GNU Affero General Public License version 3 with the additional terms under
section 7 reproduced in `LICENSE`. Third-party notices are preserved in
`THIRD_PARTY_NOTICES.md` (including T3 Code, MIT).

## Modifications (MC-Vector, 2026-12)

- Removed the coding features: Hydra (sub-agents), Git, worktrees, checkpoints and
  revert, GitHub, the terminal, the sidebar, the command palette, the tour, usage
  panels, captures, the ACP and OpenAI-compatible providers, and the external MCP
  manager.
- Replaced `AppModel` / `AppSettings` / `ThreadRuntime` with the smaller
  `AssistantModel`, `AssistantSettings` and `ChatRuntime`.
- Added per-conversation MCP configuration and built-in tool restrictions to the
  Claude Code and Codex providers.
- `@` mentions now list a Minecraft server's configuration files instead of a Git
  checkout's files; the diff view shows proposed configuration changes.
- Liquid Glass surfaces go through `AssistantGlassStyle` so a host app can supply
  its own glass.
- Brought back the sidebar's thread rows, rename and delete popovers and day headers
  as `History/AssistantThreadList`, a list of one server's conversations; projects,
  helpers, settling, archive and drag reordering stay removed.
- Runs on macOS 15 and later; Liquid Glass falls back to a material on macOS 15.
