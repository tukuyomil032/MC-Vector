# Welcome tour, setup guide and What's New

Three parts of the app introduce it: the welcome tour on the first launch, the guide to the first server, and What's New after an update.

## Videos of the welcome tour

The loops in `native/Resources/Tour/` show the real app, once per language. After a change to a screen they show, record them again:

```sh
native/scripts/tour-videos.sh                      # all scenes, English and Japanese
native/scripts/tour-videos.sh --locale ja plugins  # one of them
```

- The scenes are scripts in `native/Sources/MCVector/Capture/Film/` (debug builds only). They run on fixture data, with a drawn pointer; `native/scripts/lib/tour-record.swift` records only the app's own windows.
- It needs `ffmpeg` and the Screen Recording permission. The `server` scene also needs `jq`, Java 21 and the network, because it starts a real Paper server.
- Watch the result before committing it: the texts, the seam of the loop, and that no name or path of your Mac is visible.

## Light and taps of the welcome tour

A light runs around the whole screen during the tour. It starts gray, gains color with every page and ends in Apple Intelligence's colors.

- `native/Sources/MCVector/Onboarding/Glow/`: [Aurora](https://github.com/tornikegomareli/Aurora) draws it. `TourGlowPalette` mixes the colors, `TourGlowMotion` works out the shape for any moment, and `TourReactions` passes on what happens in the tour. The app uses the style `breath`; Develop › UI Playground compares it with nine others.
- `native/Sources/MCVector/Onboarding/Haptics/`: `TourHapticScore` says which taps belong to which moment. macOS plays them only while a finger is on the trackpad. Automated runs write them to the log as `[haptic]` lines instead.
- With Reduce Motion the light only changes its colors, and the run of taps before the last page's icon is left out.

## Setup guide

The guide in `native/Sources/MCVector/Onboarding/Guide/` leads from an empty server list to a running server by lighting the real controls.

- `SetupGuide` decides the step from what the app shows, never from what was clicked. A new step needs its facts there, its texts (`onboarding.guide.<name>.title` and `.text`) and, when it lights a control, a `GuideAnchor` behind that control.
- `SetupGuideRunner` reads the app and `SpotlightWindow` draws the dark part and the card in a window of its own. Clicks reach the real control through the clear hole.
- `VERIFY-guide` clicks through all of it on fixture data; `VERIFY-real-guide` does so with a real Paper server.

## What's New

After an update to a stable version (one without `-beta`), a window introduces its new features once. Someone who just installed the app sees the welcome tour instead, and when an update brings the tour too, the new features wait for the next launch.

`native/Resources/whats-new.json` holds the words in both languages. The recordings are not in the app: they are downloaded before the window opens and deleted when it closes. `native/scripts/whats-new-media.mjs` looks after them.

Before a stable release:

1. Add the version with its features to `whats-new.json`, without `video`. List the most important first:

   ```json
   {
     "releases": [
       {
         "version": "1.0.0",
         "features": [
           {
             "id": "files",
             "en": { "title": "A new file browser", "text": "Four views and Quick Look." },
             "ja": { "title": "新しいファイル画面", "text": "4つの表示とクイックルック。" }
           }
         ]
       }
     ]
   }
   ```

2. Record `<id>-en.mp4` and `<id>-ja.mp4` for each, 1520 × 940, close to what they show: `native/scripts/tour-videos.sh --locale ja --whats-new 1.0.0`, then the same with `en`. The scenes are `NEWFILM-…` in `Capture/Film/`. The window covers the two upper corners with its buttons and fades the lowest part.
3. Run `node native/scripts/whats-new-media.mjs write 1.0.0 <folder>`. It adds the address, size and SHA-256 of each recording.
4. Add the files to the `gh-pages` branch in `whats-new/1.0.0/`, next to the update feeds; releases keep them. The app takes only files that match the JSON, so do not replace them later.
5. Merge the JSON, then prepare the release as usual. **Prepare Release PR** runs `whats-new-media.mjs check` and stops when a feature, a language or a recording is missing.

`WhatsNewRules` decides, `WhatsNewMedia` downloads, and `WhatsNewCoordinator` brings them together. `VERIFY-whats-new` goes through several launches with a server on this Mac. Develop › UI Playground shows the window with sample features.
