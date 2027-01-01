# Files and the editor

Look through the server's folder, and change its configuration without leaving the app.

[日本語](../ja/guide/files.md)

## Find a file

Click **Files** in the sidebar. It works like the Finder: icons, list, columns, and gallery, with folders that open by double-click.

![The Files view changes from a list to icons and to a gallery](../images/readme/en/files.webp)

Plugins, worlds, and logs have their own icons. Files you delete go to the Trash, and you can undo it.

## See what is in a world

Select the `world` folder in the gallery, or open **Get Info**. You see its seed, version, game mode, and when it was last played.

<img src="../images/guide/en/world-info.webp" width="440" alt="The world folder in the gallery, with its seed, version and game mode">

## Change a configuration file

**1.** Double-click a file, such as `server.properties`.

**2.** Change the value. Suggestions appear while you type. Press Tab to accept one, or ⌃Space to see them at any time.

**3.** Press ⌘S.

![The editor completes the hardcore setting and offers its values](../images/readme/en/editor.webp)

- **Hover over a setting** to read what it does.
- **A wrong value is underlined**, for example a word where a number belongs.
- **Most changes need a restart** of the server.

For the usual settings, the [server settings](settings.md) are easier, because they have switches and menus.

## Check a file for mistakes

Select a JSON, YAML, or `.properties` file, and click **Check Format** in the toolbar. MC-Vector lists the lines with a mistake, and opens the editor there.

## If something does not work

- **The file cannot be edited**: The editor opens text in UTF-8 up to 5 MB. World data such as `level.dat` can be viewed, but not changed.
- **"The file was changed outside the editor"**: The server or the assistant has written to it. Choose **Reload** to get their version, or **Overwrite** to keep yours.
- **The server overwrites your change**: Some servers write their files when they stop. Stop the server first, then change the file.
