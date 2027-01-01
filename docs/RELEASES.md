# Releases

How a version of each edition is prepared and published, and what to do when something fails. [All documents](README.md)

Both editions are released from `main` with the same command, and each has its own version number. Workflows on GitHub do the work, and a person approves it by merging a pull request.

- [Overview](#overview)
- [Releasing a version](#releasing-a-version)
- [What's New](#whats-new)
- [Changelogs](#changelogs)
- [What the workflow does](#what-the-workflow-does)
- [When a release fails](#when-a-release-fails)
- [Reading a crash report](#reading-a-crash-report)
- [Rules to keep](#rules-to-keep)
- [Tests](#tests)

## Overview

| | Native | Tauri |
|---|---|---|
| Tag | `native-v1.2.3` | `v1.2.3` |
| Version in | `native/version.env` | `package.json`, `src-tauri/tauri.conf.json`, `src-tauri/Cargo.toml`, `Cargo.lock` |
| Changelog | `native/CHANGELOG.md` | `CHANGELOG.md` |
| Files | ZIP for both processors | DMG for each processor, installer for Windows |
| Homebrew (stable) | `Casks/mc-vector-native.rb` | `Casks/mc-vector.rb` |

```mermaid
flowchart LR
    cmd[just release] --> prepare[Prepare Release PR]
    prepare --> pr[Pull request]
    pr -->|edit notes, merge| release[Release workflow]
    release --> gh[GitHub Release]
    release --> feed[Update feeds]
    release --> brew[Homebrew]
```

## Releasing a version

1. Sign in once with `gh auth login`, and go to an up-to-date `main`.
2. For a stable Native version, prepare [What's New](#whats-new) first.
3. Run `just release`, or `bun run release`. Choose the edition and enter the version.
4. Wait for the pull request `release/<tag>` of the workflow **Prepare Release PR**.
5. Rewrite its changelog entry for the people who use the app.
6. Merge it. **This publishes the version.**

The version is `X.Y.Z` or `X.Y.Z-beta.N`. It must be higher than the newest stable and the newest beta version of this edition, and its tag must not exist.

## What's New

After an update to a stable version, the Native app shows its new features. [ONBOARDING.md](ONBOARDING.md#whats-new) explains how. Before the release:

1. Add the version to `native/Resources/whats-new.json`, with the most important feature first. Each one has an `id`, and a `title` and `text` in `en` and `ja`:

   ```json
   {
     "version": "1.1.0",
     "features": [
       {
         "id": "files",
         "en": { "title": "A new file browser", "text": "Four views and Quick Look." },
         "ja": { "title": "…", "text": "…" }
       }
     ]
   }
   ```

2. Record a video for each feature and language, 1520 × 940: `native/scripts/tour-videos.sh --whats-new 1.1.0`. Each feature needs a scene `NEWFILM-<id>`, see [CAPTURES.md](CAPTURES.md#films).
3. Run `node native/scripts/whats-new-media.mjs write 1.1.0 <folder>`. It adds the address, size and SHA-256 of each video to the JSON file.
4. Put the videos on the branch `gh-pages` in `whats-new/1.1.0/`.
5. Merge the JSON file into `main`, then start the release.

The preparation stops if a feature, a language or a video is missing. Beta versions need none of this.

## Changelogs

- **The entry is made from the commits.** Their prefixes decide the section, see [CONTRIBUTING.md](../CONTRIBUTING.md#commit-messages).
- **The Native changelog** has changes in `native/`, `crates/mcvector-core/` and `crates/mcvector-ffi/`. The Tauri changelog has everything except changes only in `native/`.
- **A beta version** lists what changed since the beta before it, or since the last stable version. **A stable version** lists everything since the last stable version.
- **The Native app's update window** shows only Breaking Changes, Features, Bug Fixes and Performance. Other sections are on the release page.

## What the workflow does

`release.yml` starts when a version file changes on `main`. Only one release runs at a time.

1. **Check:** The version is valid and new, all version files agree, and only one edition changed.
2. **Build:** The Native app for both processors, or the Tauri app for three systems. The Native build also checks the version, the signature and both processors in the finished app.
3. **Sign:** The files get a signature for the updater, see [UPDATES.md](UPDATES.md#keys).
4. **Publish:** The GitHub Release with its tag and the notes from the changelog. A beta version is marked as a prerelease.
5. **Feeds:** The new version is added to the update feeds on `gh-pages`.
6. **Homebrew:** For a stable version, the Cask on `main` gets the new version and checksum.

## When a release fails

Run `just release` again with the same edition and version. Since `main` already has this version, the command offers a retry and asks for confirmation.

- **It continues only if** the tag and the GitHub Release do not exist.
- **If other changes were merged in the meantime**, the retry first opens a pull request that adds them to the changelog. Merge it, and run the command once more.
- **If `main` changes after your confirmation**, the retry stops. Start it again.

| Problem | What to do |
|---|---|
| The preparation says something about What's New | Finish the steps in [What's New](#whats-new) |
| The build failed | Fix it with a normal pull request, then run the command again |
| The tag or GitHub Release exists already | Look at what was published. The command does not change an existing release. |
| The version is published, but the feed or Cask failed | Run the failed jobs of the workflow again. Building is a job of its own, so they use the same files. |

## Reading a crash report

Release builds contain no symbols. The workflow keeps them for 90 days as the artifact `native-dsym-<version>`. To turn an address into a function name:

```sh
atos -o MCVector.dSYM/Contents/Resources/DWARF/MCVector -arch arm64 -l <load address> <address>
```

## Rules to keep

- **Change version files only through the command.** A change on `main` starts a release.
- **Release one edition at a time.**
- **Never replace a published file.** Publish a new version instead.
- **Write the notes for users.** They see them in the app before updating.

## Tests

| What | Where |
|---|---|
| Versions, changelog, command, feeds, Cask | `tests/scripts/` with `bun run test` |
| Sparkle's feed, What's New | `node --test native/scripts/*.test.mjs` |

Related: [UPDATES.md](UPDATES.md), [BUILD.md](BUILD.md), [ONBOARDING.md](ONBOARDING.md), [TESTING.md](TESTING.md).
