# Connect several servers

Let players join one address, and move between your servers without leaving.

[日本語](../ja/guide/proxy.md)

A proxy is the way in. Players join the proxy, and it passes them on to a server behind it. This guide uses Velocity and two Paper servers, `lobby` and `survival`.

<img src="../images/guide/en/proxy-overview.webp" width="640" alt="Players join Velocity, which is connected to lobby and survival">

## Prepare the servers

**1.** [Create](first-server.md) the two Paper servers, and start each one once. Then stop them.

**2.** Create a third server, and choose **Velocity** as its software.

## Connect them

**1.** Click **Proxy Network** in the sidebar.

**2.** Click the servers on the right that belong to the network. The new port of each server appears below its name.

![The Proxy Network page with Velocity in the middle, connected to survival and lobby](../images/guide/en/proxy.webp)

**3.** Click **Build Network**, and confirm.

This gives each server its own port and sets `online-mode` to `false`, because the proxy now checks the accounts.

## Set up the proxy

The proxy needs a few lines in its own files. Click **View Setup Guide**. It shows each step, with the text to copy. This is what you do there:

1. Get Velocity ready.
2. Write the two servers into `velocity.toml`.
3. Protect the servers with a shared secret, so that nobody can go around the proxy.

> [!IMPORTANT]
> Do not skip the protection. With `online-mode` set to `false`, a server does not check who is joining.

## Join it

**1.** Start the two Paper servers, then Velocity.

**2.** Join the address of the proxy in Minecraft.

**3.** Type `/server survival` in the chat to move to the other server.

## If something does not work

- **You cannot join**: Check three things: the ports in `velocity.toml`, the secret, and `online-mode`.
- **Velocity does not start**: It needs a newer Java than older Minecraft servers. Add one in **Settings › Java**.
- **You want to use a server alone again**: Turn **Online Mode** back on in its settings first.
