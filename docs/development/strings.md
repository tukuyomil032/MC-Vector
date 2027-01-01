# Strings

The texts come from two sources, and `native/Resources/Localizable.xcstrings` (a String Catalog) holds both:

- The React dictionaries `src/i18n/locales/en.ts` and `ja.ts`. They are the source of truth for every text the Native edition shares with the React UI.
- `native/Resources/native-strings.json`, for texts only the Native edition uses. Each key has `en` and `ja` values, and its keys must not exist in the React dictionaries.

After changing either source, regenerate the catalog and commit it:

```sh
bun native/scripts/sync-strings.ts
```

The output is deterministic. `native/test.sh --check-strings` fails while the committed catalog is out of date. `build.sh` compiles the catalog with `xcstringstool` into `en.lproj` and `ja.lproj` inside the app bundle.

In Swift, look texts up with `L10n.t("react.key", ["name": value])`. React's `{name}` placeholders are kept and filled by name. The language follows `locale` in the shared `config.json`, otherwise the system language.
