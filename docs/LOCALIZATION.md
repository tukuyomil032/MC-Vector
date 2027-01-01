# Localization

How MC-Vector's texts are stored and shown in English and Japanese. [All documents](README.md)

The Native edition shares its texts with the Tauri edition and adds its own. A script joins both into one String Catalog, and `L10n` in `native/Sources/MCVector/App/L10n.swift` looks texts up.

- [Where texts come from](#where-texts-come-from)
- [Changing a text](#changing-a-text)
- [Using a text in Swift](#using-a-text-in-swift)
- [The language](#the-language)
- [Texts of other modules](#texts-of-other-modules)
- [Rules to keep](#rules-to-keep)
- [Tests](#tests)

## Where texts come from

```mermaid
flowchart LR
    react["src/i18n/locales/en.ts, ja.ts"] --> sync[sync-strings.ts]
    native[native-strings.json] --> sync
    sync --> catalog[Localizable.xcstrings]
    catalog -->|build.sh| app["en.lproj and ja.lproj in the app"]
```

| File | Content |
|---|---|
| `src/i18n/locales/en.ts`, `ja.ts` | Texts of the Tauri edition. The Native edition uses them too. |
| `native/Resources/native-strings.json` | Texts only the Native edition has, each with `en` and `ja`. |
| `native/Resources/Localizable.xcstrings` | Written by the script. Never edit it. |

## Changing a text

1. Change it in one of the sources. New texts for the Native edition only go into `native-strings.json`.
2. Run `bun native/scripts/sync-strings.ts`.
3. Commit the source and the catalog together.

The script stops if a key is in both sources, or if Japanese has a key that English lacks. A missing Japanese text is only a warning there, but `L10nTests` fails. The same input always gives the same file.

## Using a text in Swift

```swift
L10n.t("server.toast.available", ["version": "2.1.0"])
```

- **Values are filled in by name:** `{version}` in the text becomes the value. The order does not matter, so each language can put it where it belongs.
- **If a text is missing**, the English one appears, and after that the key itself.
- **`L10n.optional(_:)`** returns nothing instead of the key.
- **`L10n.help(_:)`** returns the description of a setting, `native.help.<key>`.
- **`L10n.english(_:)`** returns the English text. The settings search uses it.
- **Errors of the core** have the key `error.<code>`, see [CORE.md](CORE.md#error-codes).

## The language

- **The choice is `locale` in `config.json`**, so both editions use the same language. Without it, the system's language decides, and English is used if it is neither of the two.
- **A change shows at once.** `L10n` reads `LanguageState`, which SwiftUI observes, so views draw themselves again.
- **Numbers and dates** follow the app's language and not the system's.

## Texts of other modules

| Module | Texts |
|---|---|
| FilesKit | Its own, in both languages. The app passes its language on. |
| `AIAssistantCore`, `AIAssistantUI` | From the app's catalog, through `AssistantStrings`. |
| `GlassIntroKit` | Its own catalog in `native/Sources/GlassIntroKit/Resources/`. |
| Names of `server.properties` keys | `native/Resources/PropertiesLayout.json`, in both languages. |
| Descriptions of config keys | `native/Resources/ConfigSchemas/`, in both languages. |
| What's New | `native/Resources/whats-new.json`, in both languages. |

## Rules to keep

- **Every new text needs both languages.**
- **Never translate** keys, values, file names and commands of Minecraft.
- **Do not join sentences from parts.** Use one text with placeholders.
- **Write errors so that the user knows what to do next.**

## Tests

- `native/test.sh --check-strings` fails when the catalog is not up to date.
- `native/Tests/MCVectorTests/App/L10nTests.swift` checks that every text has both languages with the same placeholders, and that every key used in the code exists.
- Captures can be made in both languages with `--locale en` and `--locale ja`, see [CAPTURES.md](CAPTURES.md).

Related: [SETTINGS.md](SETTINGS.md), [CORE.md](CORE.md), [BUILD.md](BUILD.md), [TAURI.md](TAURI.md).
