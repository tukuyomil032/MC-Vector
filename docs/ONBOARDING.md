# Onboarding and What's New

How MC-Vector introduces itself: the welcome tour, the setup guide for the first server, and What's New after an update. [All documents](README.md)

The code is in `native/Sources/MCVector/Onboarding/` and `native/Sources/MCVector/WhatsNew/`.

- [When each part opens](#when-each-part-opens)
- [Who does what](#who-does-what)
- [Welcome tour](#welcome-tour)
- [Setup guide](#setup-guide)
- [What's New](#whats-new)
- [Recording the videos](#recording-the-videos)
- [Storage](#storage)
- [Limits](#limits)
- [Rules to keep](#rules-to-keep)
- [Tests](#tests)

## When each part opens

| Part | By itself | By the user |
|---|---|---|
| Welcome tour | Once on each Mac with macOS 26 | Settings › About |
| Setup guide | After the tour, for people without a server. On macOS 15 once, if there is no server. | Settings › About |
| What's New | Once after an update to a stable version | |

- **Someone new sees the tour and not What's New**, because everything is new to them. `WhatsNewRules.Traces` holds what tells a new user from an updated one.
- **If an update brings both**, What's New waits for the next launch.
- **Tests and captures see none of this** (`OnboardingRules.isAutomated`), unless they ask for it.

## Who does what

| Type | File | Role |
|---|---|---|
| `OnboardingRules` | `OnboardingRules.swift` | Decides whether the tour or the guide opens. |
| `OnboardingCoordinator` | `OnboardingCoordinator.swift` | Shows the tour and remembers it. |
| `DesktopStage` | `DesktopStage.swift` | Dims the desktop and shows a view over it. |
| `TourPage`, `TourView` | `Tour/TourPages.swift`, `Tour/TourView.swift` | The pages of the tour. |
| `TourPreferences` | `Tour/TourPreferences.swift` | Saves the choices made in the tour. |
| `SetupGuide` | `Guide/SetupGuide.swift` | Works out the step of the guide from what the app shows. |
| `SetupGuideRunner` | `Guide/SetupGuideRunner.swift` | Reads the app and moves the guide on. |
| `SpotlightWindow` | `SpotlightWindow.swift` | Darkens everything except one control. |
| `WhatsNewRules` | `WhatsNewRules.swift` | Decides which version's features are shown. |
| `WhatsNewMedia` | `WhatsNewMedia.swift` | Downloads, checks and deletes the recordings. |
| `WhatsNewCoordinator` | `WhatsNewCoordinator.swift` | Brings both together and remembers what was seen. |

## Welcome tour

The tour covers the whole desktop. It starts with a short film and then has these pages: welcome, server, plugins, files, editor, backups, assistant, mark, providers, models and ready. The page for models is left out if no AI is chosen.

- **Each page** has a loop recorded from the real app or something to choose, a headline, and a line of explanation.
- **Choices are saved at once**, under the same keys as in the Settings window.
- **The user leaves each page with a button.** Nothing moves on by itself.
- **At the end** the app's icon flies to the About page, where the tour can be opened again.
- **Skipping or closing counts as seen.** Quitting the app in the middle does not, so the tour opens again.

### Film, light and haptics

- **The film** is drawn with `GlassIntroKit`, a modified copy of a package under the Apache License 2.0. `NOTICE` in its folder has the details.
- **A light runs around the screen.** [Aurora](https://github.com/tornikegomareli/Aurora) draws it. `TourGlowPalette` mixes its colors, which grow stronger with each page, and `TourGlowMotion` works out its shape.
- **Haptics** are in `TourHaptics`. macOS plays them only while a finger is on the trackpad.
- **With Reduce Motion**, the light only changes its colors, parts appear all at once, and the run of taps on the last page is left out.

## Setup guide

The guide leads from an empty list to a running server in the real app. It darkens the window, leaves the next control clear, and shows a card beside it.

```mermaid
flowchart LR
    add[Add a server] --> method[Create or import]
    method --> form[Fill in the form]
    form --> start[Start]
    start --> ask[EULA and Java if needed]
    ask --> boot[Wait for the server]
    boot --> done[Running]
    done --> join[How to join]
```

- **The step follows from what the app shows**, and never from what was clicked. A menu, a shortcut or Cancel therefore leads to the right step too.
- **Clicks reach the real control.** macOS sends a click on a fully clear pixel to the window below.
- **"Running" means** that the console said `Done (`.
- **If the start takes long**, the card points to the console. If it crashes, the card says so.

To add a step:

1. Add a case to `SetupGuide` and the facts that lead to it.
2. Add its texts `onboarding.guide.<name>.title` and `.text`.
3. If it lights a control, put a `GuideAnchor` behind that control and add it to `GuideTarget`.

## What's New

A window shows the new features of a version, one at a time, each with a recording.

- **The texts are in the app**, in `native/Resources/whats-new.json`. The recordings are on the website of the update feeds.
- **The recordings are downloaded at launch**, when there is something to show. Each one must have the size and SHA-256 from the JSON file.
- **The window opens when all are there** and the user is not busy: no open sheet, no typing, and no tour. If that takes too long, it waits for the next launch.
- **After closing it**, the recordings are deleted, so they do not take up space.
- **Beta versions show nothing.** The next stable version does.

What to prepare before a release is in [RELEASES.md](RELEASES.md#whats-new).

## Recording the videos

The loops of the tour are in `native/Resources/Tour/`, one for each language. Record them again after changing a view that they show:

```sh
native/scripts/tour-videos.sh                      # all scenes in both languages
native/scripts/tour-videos.sh --locale ja plugins  # one of them
```

The scenes are scripts in `native/Sources/MCVector/Capture/Film/` and run on sample data with a drawn pointer. [CAPTURES.md](CAPTURES.md#films) has what the script needs. Watch the result before committing it: the texts, the point where the loop starts again, and that no name or path of your Mac can be seen.

## Storage

| Where | Content |
|---|---|
| `onboarding.tourVersion` | Number of the last tour that was seen |
| `onboarding.guideShown` | The guide opened by itself (macOS 15) |
| `whatsNew.seenVersion` | Last version whose features were seen |
| `com.tukuyomi032.mcvector.native/whats-new/` in the caches folder | Recordings until they were seen |

## Limits

| What | Value | Constant |
|---|---|---|
| Wait for the recordings | 10 seconds | `showWhenReady(within:…)` |
| Start that counts as slow | 90 seconds | `SetupGuide.slowBoot` |
| Rest at the end of a recording | 3 seconds | `WhatsNewVideo.swift` |

## Rules to keep

- **Raise `OnboardingRules.tourVersion`** only if everyone should see the tour again.
- **Create `WhatsNewCoordinator` before `AppUpdater`.** Sparkle saves its own key when it starts, and a new user would then look like an updated one.
- **Show the real app in recordings**, not drawings of it.
- **Do not replace published recordings.** Apps that are already installed accept only the files that their JSON describes.
- **Give every new motion a calm version** for Reduce Motion.

## Tests

| What | Where |
|---|---|
| Rules, pages, guide, light, haptics | `native/Tests/MCVectorTests/Onboarding/` |
| What's New | `native/Tests/MCVectorTests/WhatsNew/` |
| Film | `native/Tests/GlassIntroKitTests/` |
| In the running app | `VERIFY-tour`, `VERIFY-tour-reduced`, `VERIFY-guide`, `VERIFY-whats-new` |
| With a real Paper server | `VERIFY-real-guide` |

Related: [SETTINGS.md](SETTINGS.md), [SERVERS.md](SERVERS.md), [UPDATES.md](UPDATES.md), [CAPTURES.md](CAPTURES.md).
