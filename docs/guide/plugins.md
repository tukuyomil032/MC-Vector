# Plugins and mods

Search, install, and update plugins without downloading files yourself.

[日本語](../ja/guide/plugins.md)

Plugins need a server such as Paper. A Vanilla server cannot load them. On Fabric, Forge, and NeoForge servers, this page shows mods.

## Install one

**1.** Click **Plugins / Mods** in the sidebar.

**2.** Choose a site at the top, and search. Each result says whether it suits your server.

![WorldEdit is found and installed](../images/readme/en/plugins.webp)

| Site | Good to know |
|---|---|
| **Modrinth** | Plugins and mods. A good place to start. |
| **Hangar** | The site of the Paper team. |
| **SpigotMC** | Many older plugins. They have no checksum, so MC-Vector cannot verify the download. |

**3.** Click **Install**, and check what will be added. Other plugins that it needs are included.

<img src="../images/guide/en/install-plugin.webp" width="460" alt="The question whether to install Chunky, with the name of the file">

**4.** Start or restart the server. Plugins are loaded at the start.

To choose an older version, open the plugin's details and go to its versions.

## Update them

Open **Installed**, and click **Update All**. Plugins that you added by hand stay as they are.

Make a [backup](backups.md) before a large update.

## Turn one off or remove it

Open **Installed**.

- **The switch** turns a plugin off and keeps its file. This is a good way to find out which plugin causes a problem.
- **Uninstall** removes it. Its settings folder stays, so nothing is lost if you install it again.

Both take effect at the next start.

## If something does not work

- **"Incompatible"**: The plugin does not list your Minecraft version or software. Choose another version of it, or another plugin.
- **A plugin from SpigotMC is refused**: Turn on **Allow unverified plugin downloads** in **Settings › General**. Only do this for plugins that you trust.
- **The server does not start any more**: Turn off the newest plugin, and try again. The reason is in the **Console**.
