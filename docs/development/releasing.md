# Releasing

Both editions are released from `main` with the same command. Their versions are independent: Tauri tags are `vVERSION`, Native tags are `native-vVERSION`.

## Prepare a release

1. Sign in to the [GitHub CLI](https://cli.github.com/) with `gh auth login`.
2. Run `just release` on `main`, choose Tauri or Swift, and enter the exact version: `X.Y.Z` or `X.Y.Z-beta.N`, with or without a leading `v`. It must be newer than the latest stable and beta releases of that edition.
3. The **Prepare Release PR** workflow checks the version and the tags, updates the version files, writes the next changelog entry, and opens a pull request.
4. Rewrite the changelog entry for the people who use the app, then merge the pull request. Merging publishes the release right away.

The **Release** workflow builds the app, creates the GitHub Release, and updates the update feeds. Beta versions become GitHub prereleases.

## Changelogs

| Edition | File | Changes it covers |
| --- | --- | --- |
| Tauri | `CHANGELOG.md` | everything except changes only under `native/` |
| Native | `native/CHANGELOG.md` | `native/`, `crates/mcvector-core/` and `crates/mcvector-ffi/` |

A beta entry covers the commits since the previous beta of the same series, or since the latest stable release for `beta.1`. A stable entry covers everything since the previous stable release, including what the beta entries already list. Beta entries stay in the file.

Commit prefixes decide the section; see [Commit messages](../../CONTRIBUTING.md#commit-messages). The Native app's updater shows only the sections Breaking Changes, Features, Bug Fixes and Performance, so notes under another heading appear on the release page alone.

## When a release fails

Run `just release` again with the same edition and version. The command checks the tag and the GitHub Release, shows the current `main` commit, and asks before it starts a retry. If changes merged after the preparation pull request need notes, the retry first opens a pull request that adds them; merge it and run the command once more. A retry stops if the tag or the GitHub Release already exists.

## Update channels

People choose **Stable** or **Beta** in the app's settings. Stable is the default, and the choice survives updates. Going back to Stable never downgrades the app: updates resume when a stable version is newer than the installed one.

In the Tauri edition, beta releases update the beta feeds. Stable releases update the stable feeds and move the beta feeds forward when the stable version is newer. The old `latest.json` feed stays stable-only for older app versions. An app version without the channel setting needs its first beta installed by hand.

## Native updates (Sparkle)

The Native app uses Sparkle 2 and the appcast at `https://tukuyomil032.github.io/MC-Vector/appcast.xml`.

- `native/version.env` holds the version. `MCVECTOR_APP_VERSION` overrides it for one build. The build number is the number of git commits, which Sparkle uses to order updates.
- The release workflow builds and signs the universal ZIP and adds its Markdown notes to `appcast.xml` on `gh-pages`. Prereleases get Sparkle's `beta` channel; stable items have none.
- Stable releases also update the `mc-vector-native` Homebrew Cask.
- Updates are signed with an EdDSA key pair made by Sparkle's `generate_keys`. The public key is in `native/Resources/sparkle-public-key.txt`, or in `SPARKLE_PUBLIC_ED_KEY` while building. The private key is the GitHub Actions secret `SPARKLE_ED_PRIVATE_KEY`; never commit it.
- `SUEnableAutomaticChecks` is `false` in debug builds and `true` in `--release` builds. `SPARKLE_ENABLE_AUTOMATIC_CHECKS` overrides it. Sparkle stores the person's later choice. Checking by hand always works, and updates are never downloaded or installed by themselves.
- Before a stable Native release, prepare [What's New](tour-and-whats-new.md#whats-new). The release pull request is not made while something is missing.

## Debug symbols of releases

`--release` builds strip the executable before signing and keep its symbols in `native/.build/dsym/MCVector.dSYM`. The release workflow stores that folder as the artifact `native-dsym-VERSION` for 90 days; it is not part of the published files. To read an address from a crash report:

```sh
atos -o MCVector.dSYM/Contents/Resources/DWARF/MCVector -arch arm64 -l <load address> <address>
```
