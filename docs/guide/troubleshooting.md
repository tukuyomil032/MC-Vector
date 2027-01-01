# When something goes wrong

The most common problems, and what to do about them.

[日本語](../ja/guide/troubleshooting.md)

## The server does not start

Open **Console**, and read the last red lines.

| What it says | What to do |
|---|---|
| The port is in use, `Address already in use` | Another server uses the port. Stop it, or choose another port in the settings. |
| A newer Java is needed, `UnsupportedClassVersionError` | Set **Java Runtime** to **Automatic** on the **Server** page of the settings, and start again. |
| `OutOfMemoryError` | Raise **Memory** on the same page, but leave some for your Mac. |
| The name of a plugin | [Turn that plugin off](plugins.md#turn-one-off-or-remove-it), and start again. |

## The server stops by itself

The **Console** shows why. To get it running again at once, turn on **Auto Restart on Crash** on the **Automation** page of the settings. It tries a few times and then gives up, so the cause still needs to be fixed.

## Nobody can join

- **From the same Mac**: Use `localhost`, and the same Minecraft version as the server.
- **From the same home**: Use the address of your Mac in the network, and allow incoming connections if macOS asks.
- **Over the internet**: See [Play with friends over the internet](public-access.md).
- **Only some players**: Check the [whitelist and the bans](players.md).

## The game lags

Look at the **Dashboard**. 20 TPS is the full speed.

- **The memory is almost full**: Raise **Memory** in the settings.
- **The CPU is high**: Lower the view distance and the simulation distance on the **World** page.
- **It began with a plugin**: Turn it off, and compare.

## Something was deleted or broken

- **A file**: Look in the Trash, or press undo in the Files view.
- **A world or the configuration**: [Restore a backup](backups.md#go-back-to-one).

## Ask for help

[Open an issue](https://github.com/tukuyomil032/MC-Vector/issues). Say what you did, what happened, and which version of MC-Vector you use. It is under **Settings › About**.

Logs can contain the names and addresses of players, and sometimes passwords. Remove them before you post a log.

Your servers are in `~/Library/Application Support/com.tukuyomi032.mcvector`. They stay there when you remove the app.
