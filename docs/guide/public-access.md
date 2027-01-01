# Play with friends over the internet

Give your server a public address, without changing your router.

[日本語](../ja/guide/public-access.md)

MC-Vector uses [ngrok](https://ngrok.com) for this. You need an ngrok account; a free one is enough to start.

> [!IMPORTANT]
> Anyone who knows the address can try to join. [Turn on the whitelist](players.md#let-only-your-friends-join) first.

## Get a token

**1.** Sign in at [dashboard.ngrok.com](https://dashboard.ngrok.com).

**2.** Click **Your Authtoken** on the left, and copy it.

The token is like a password. Do not show it to anyone. MC-Vector keeps it in the keychain of your Mac.

## Open the server

**1.** Press ⌘; to open the server settings, and choose **Public Access**.

**2.** Turn on **Public Access (ngrok)**. The first time, paste the token and click **Save and Connect**.

<img src="../images/guide/en/ngrok-token.webp" width="460" alt="The field for the ngrok token">

**3.** Wait for **ONLINE**, then click **Copy** next to the address, and send it to your friends.

![The Public Access page, online, with the public address and the log of ngrok](../images/guide/en/public-access.webp)

**4.** Start the server, if it is not running yet.

Your friends enter the address under **Multiplayer › Direct Connection**. You can still join with `localhost`.

## Close it again

Turn the switch off. The address also stops working when you quit MC-Vector. The next time, you may get a new address, so send it again.

Only one server can be public at a time.

## If something does not work

- **It does not go online**: Read the log below the address. If ngrok wants you to verify your account, do that on its website.
- **The token is not accepted**: Copy all of it again, without spaces, and click **Change Token**.
- **Friends cannot join**: Check that the server is running, that you can join with `localhost`, and that your friends are on the whitelist.
