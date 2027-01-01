# Ask the AI assistant

Say what you want, and the assistant does it on your server. It asks before it changes something.

[日本語](../ja/guide/assistant.md)

You need one of these. MC-Vector has no account of its own and needs no API key.

| Assistant | What you need |
|---|---|
| **Claude** | Claude Code, signed in with `claude auth login` in Terminal |
| **Codex** | Codex, signed in with `codex login` in Terminal |
| **Apple Intelligence** | macOS 26 and Apple Intelligence turned on. It runs on your Mac and can do fewer things. |

## Ask something

**1.** Select a server in the sidebar, and click the sparkles button at the top right.

**2.** Choose the assistant and, if you like, the model below the text field.

**3.** Write what you want, and press Return.

![Apple Intelligence lists the installed plugins](../images/readme/en/apple-intelligence.webp)

Some things to try:

- "Why did the server stop?"
- "Install a plugin that lets players protect their land."
- "Make the game harder and allow 40 players."
- "Make a backup, then change to the newest version."

Type `@` to point to a configuration file. The conversation belongs to the selected server, and the assistant cannot touch another one.

## Approve a change

Before something changes, a card shows what will happen: the lines of a file, the version of a plugin, or how many players would be disconnected. Click **Approve** or **Decline**.

<img src="../images/guide/en/approval.webp" width="440" alt="The card for installing LuckPerms, with its versions, a box to back up first, Decline and Approve">

You can choose on the card too, such as another version. Leave **Back up the server first** on, and you can go back later.

## Choose what it may do

Open **Settings › AI Assistant › Permissions**.

<img src="../images/guide/en/permissions.webp" width="480" alt="The list of tools, each with a menu for its permission">

| Permission | What happens |
|---|---|
| **Automatic** | It runs without asking. At first, only tools that read do this. |
| **Ask** | A card asks you. |
| **Ask Every Time** | A card asks you, without **Approve for session**. |
| **Never** | The assistant cannot use it. |

## Come back to a conversation

Open the history in the assistant's toolbar. Conversations are kept for each server. You can search, rename, pin, and delete them.

## If something does not work

- **Claude or Codex is not found**: Open **Settings › AI Assistant › General** and click **Check Again**. If it is installed in an unusual place, set the path there.
- **It asks you to sign in**: Run the command from the table above in Terminal, then start a new conversation.
- **Apple Intelligence does too little**: Use Claude or Codex for plugins, files, and settings. Apple Intelligence starts, stops, and backs up servers, and answers questions about them.
- **You do not like the result**: Restore the backup that was made before the change. See [Backups](backups.md).
