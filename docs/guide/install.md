# Install and open

Put MC-Vector on your Mac, and get past the warning at the first start.

[日本語](../ja/guide/install.md)

You need a Mac with macOS 15 or later. These guides show the Mac app. For Windows, see [Windows](../../README.md#windows) in the README.

## Install it

**With Homebrew:**

```sh
brew tap tukuyomil032/mc-vector https://github.com/tukuyomil032/MC-Vector
brew install --cask tukuyomil032/mc-vector/mc-vector-native
```

**Without Homebrew:** Download the `MC-Vector_Native` ZIP from [Releases](https://github.com/tukuyomil032/MC-Vector/releases?q=native), open it, and drag the app into **Applications**.

## Open it the first time

macOS blocks the app at first, because it is not notarized by Apple.

**1.** Open MC-Vector, and close the warning.

**2.** Open **System Settings › Privacy & Security**, and scroll down.

**3.** Click **Open Anyway** next to MC-Vector, and confirm.

You only do this once.

## Look around

A tour shows what the app can do and lets you choose the language and a few settings. Afterwards, a guide shows on the real screen where to click for your first server. You can skip both.

To see them again, open **Settings › About** and click **Watch** or **Start** under **Guides**.

Next: [Your first server](first-server.md)

## If something does not work

- **There is no Open Anyway button**: It only appears after you tried to open the app. Open it once more, then look again.
- **You used the Tauri edition before**: Both editions share the same servers, so yours are already there. Run only one of them at a time.
