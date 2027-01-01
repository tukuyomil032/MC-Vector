# Your first server

Create a Minecraft server, start it, and join it from the same Mac.

[日本語](../ja/guide/first-server.md)

You need MC-Vector and Minecraft: Java Edition. MC-Vector gets the server itself and, if needed, Java.

## Create it

**1.** Click **Add Server** at the bottom of the sidebar, choose **Create new**, and click **Next**.

<img src="../images/guide/en/add-server.webp" width="400" alt="The question how to add a server, with Create new and Import from an existing folder">

**2.** Type a name, and choose the version that you play. Everything else can stay as it is.

<img src="../images/guide/en/create-server.webp" width="520" alt="The form for a new server, with Paper, version 1.21.10, port 25565 and 4 GB of memory">

| Field | What it means |
|---|---|
| **Server Name** | Letters, numbers, `-` and `_`, without spaces. For example `survival`. |
| **Profile Name**, **Group Name** | Optional. Servers with the same group name are listed together in the sidebar. |
| **Software** | Paper runs plugins and is a good start. Vanilla is the original from Mojang. |
| **Version** | The same version as your Minecraft. |
| **Port** | Keep `25565`, unless another server on this Mac already uses it. |
| **Memory** | The most that the server may use. 4 GB is enough for a few friends. |

**3.** Click **Create**. MC-Vector downloads the server and selects it in the sidebar.

## Start it

**1.** Click **▶** at the top right.

**2.** The first time, Minecraft asks you to accept its license, the EULA. Read it, turn on the switch, and click **Accept and start**.

<img src="../images/guide/en/eula.webp" width="480" alt="The question whether to accept the Minecraft EULA, with a link to read it">

**3.** If the right Java is missing, MC-Vector offers to get it. Click **Download Java … and Start**.

**4.** Open **Console** and wait for a line with `Done`. The first start takes longer, because Minecraft builds the world.

![A server starts, its CPU and memory charts fill, and the console opens](../images/readme/en/server.webp)

## Join it

1. Open Minecraft in the same version as the server.
2. Choose **Multiplayer**, then **Direct Connection**.
3. Enter `localhost` and join.

If you changed the port, add it to the address, such as `localhost:25566`. The dashboard shows the whole address, with a button to copy it.

## Stop it

Click **■** at the top right. Minecraft saves the world before the server stops. If you quit MC-Vector while a server is running, it asks first and then stops the server too.

## If something does not work

- **"Outdated client" or "Outdated server"**: Minecraft and the server have different versions. Change the version in the Minecraft launcher.
- **The server stops right after the start**: Open **Console**. The last red lines say why.
- **The port is already in use**: Another server is running on it. Stop that one, or choose another port in the server settings.
