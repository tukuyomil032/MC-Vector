# Updates

How both editions find and install new versions, and what the update channels mean. [All documents](README.md)

The Native edition uses [Sparkle](https://sparkle-project.org/) 2, the Tauri edition uses Tauri's updater. Both read files on the repository's `gh-pages` branch. Publishing a version is described in [RELEASES.md](RELEASES.md).

- [Channels](#channels)
- [Native edition](#native-edition)
- [Settings](#settings)
- [The feed](#the-feed)
- [Keys](#keys)
- [Tauri edition](#tauri-edition)
- [Homebrew](#homebrew)
- [Rules to keep](#rules-to-keep)
- [Tests](#tests)

## Channels

| Channel | Gets |
|---|---|
| Stable (default) | Stable versions |
| Beta | Beta versions and stable versions |

- **The choice is `updateChannel` in `config.json`**, so both editions share it, and it stays after an update.
- **Going back to Stable does not install an older version.** Updates go on when a stable version is newer than the installed one.

## Native edition

| Type | File | Role |
|---|---|---|
| `AppUpdater` | `native/Sources/MCVector/App/AppUpdater.swift` | Starts Sparkle and tells it the channel. |
| `UpdateChannel` | `native/Sources/MCVector/App/AppUpdaterHelpers.swift` | Turns the setting into Sparkle's channels. |

```mermaid
flowchart LR
    app[AppUpdater] --> sparkle[Sparkle]
    sparkle --> feed[appcast.xml]
    feed --> newer{Newer version in the channel?}
    newer -- yes --> notes[Sparkle shows the notes and asks]
    notes --> check[Download and check the signature]
    check --> install[Install and restart]
```

- **Sparkle orders versions by the build number**, which is the number of Git commits.
- **The channel is read for each check.** After a change, Sparkle soon checks again.
- **Nothing is installed without asking.**
- **Installing ends the app**, so it asks about unsaved changes and running servers first. See [APP_LIFECYCLE.md](APP_LIFECYCLE.md).
- **After an update to a stable version**, What's New opens once. See [ONBOARDING.md](ONBOARDING.md#whats-new).

## Settings

Settings › About has a button to check now, the time of the last check, the channel, and a switch for automatic checks. Automatic checks are on at first in release builds and off in debug builds. Sparkle saves the user's choice.

## The feed

The Native edition reads `https://tukuyomil032.github.io/MC-Vector/appcast.xml`. Each release adds one entry with the address of the ZIP, its signature, the build number and the notes. Beta versions have the channel `beta`, and stable versions have none. `native/scripts/sparkle-appcast.mjs` writes the file.

## Keys

Sparkle accepts only files signed with an EdDSA key.

| Key | Where |
|---|---|
| Public | `native/Resources/sparkle-public-key.txt`, or `SPARKLE_PUBLIC_ED_KEY` during a build |
| Private | The GitHub Actions secret `SPARKLE_ED_PRIVATE_KEY` |

- **A build without a public key cannot update itself**, and the app then leaves Sparkle out.
- **`SPARKLE_ENABLE_AUTOMATIC_CHECKS`** changes the first value of automatic checks for a build.
- **The release workflow checks** that the public key fits and that the signature is valid.

## Tauri edition

- **Feeds:** `updates/stable-<target>.json` and `updates/beta-<target>.json`, one for each system and processor.
- **A beta version** changes the beta feeds. A stable version changes the stable feeds, and the beta feeds too if it is newer.
- **`latest.json`** is for old versions without channels and has only stable versions. From such a version, the first beta has to be installed by hand.
- **Files are signed** with Tauri's key, the secret `TAURI_SIGNING_PRIVATE_KEY`.

## Homebrew

`Casks/mc-vector-native.rb` and `Casks/mc-vector.rb` point to the newest stable versions. The release workflow updates them.

## Rules to keep

- **Never commit the private key.**
- **Never replace a published file.** Its signature and size are in the feed.
- **Do not lower the build number.** Sparkle would not offer the version.
- **Keep the address of the feed.** Installed versions know only this one.

## Tests

| What | Where |
|---|---|
| Channels, texts of the last check | `native/Tests/MCVectorTests/App/AppUpdaterTests.swift`, `AppUpdaterHelpersTests.swift` |
| Writing the feed | `node --test native/scripts/sparkle-appcast.test.mjs` |
| The Tauri updater with a local feed | `bun run test:updater:local` |

Related: [RELEASES.md](RELEASES.md), [BUILD.md](BUILD.md), [SETTINGS.md](SETTINGS.md), [APP_LIFECYCLE.md](APP_LIFECYCLE.md).
