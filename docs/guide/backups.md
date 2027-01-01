# Backups

Save the whole server, and go back to it when something goes wrong.

[日本語](../ja/guide/backups.md)

A backup is a ZIP of the server's whole folder: worlds, plugins, and configuration.

## Make one

**1.** Click **Backups** in the sidebar, then **Create Backup**.

**2.** Give it a name if you like, and click **Create**.

<img src="../images/guide/en/create-backup.webp" width="480" alt="The form for a backup, with a name, the compression level and the size of the server">

**3.** If the server is running, MC-Vector asks whether to stop it. It starts again when the backup is done.

![A backup is created and appears in the list](../images/readme/en/backups.webp)

Click **Tag** to add a word such as `before-update`, so you find the right one later.

## Go back to one

**1.** Stop the server.

**2.** Click **Restore** next to the backup, and confirm.

> [!WARNING]
> Restoring replaces the whole folder. Everything that was built or changed since that backup is gone. If you are not sure, make a backup of the current state first.

## Let it happen by itself

**1.** Press ⌘; to open the server settings, and choose **Automation**.

**2.** Turn on **Auto Backup**, and choose how often: every few minutes, daily, or weekly.

**3.** Choose how many to keep and for how long, and save with ⌘S.

![The Automation page with restart after a crash, automatic backups and notifications](../images/guide/en/automation.webp)

- **Players are disconnected for a moment**, because the server stops for the backup. Choose a quiet time.
- **It only works while MC-Vector is open** and the server is running.
- **Only automatic backups are cleaned up.** The ones you made yourself stay until you delete them.

## If something does not work

- **Restore cannot be clicked**: The server is still running. Stop it first.
- **The disk is getting full**: Delete old backups, or keep fewer automatic ones.
- **The memory setting did not come back**: Settings that belong to MC-Vector, such as the memory, are not part of a backup.
