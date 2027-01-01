# Editor

How the text editor works: opening and saving, suggestions, documentation of keys, and marking of wrong values. [All documents](README.md)

The editor opens inside the Files view. It is made for the configuration files of a server and knows their keys and values. The text view is [STTextView](https://github.com/krzyzanowskim/STTextView), the logic for suggestions is the module `MCVectorEditorKit`, and the connection of both is in `native/Sources/MCVector/Files/`.

- [Entry points](#entry-points)
- [Who does what](#who-does-what)
- [Opening and saving](#opening-and-saving)
- [Suggestions](#suggestions)
- [Hover card](#hover-card)
- [Wrong values](#wrong-values)
- [Config schemas](#config-schemas)
- [Colors and themes](#colors-and-themes)
- [Settings](#settings)
- [Limits](#limits)
- [Rules to keep](#rules-to-keep)
- [Tests](#tests)

## Entry points

| Action | Where |
|---|---|
| Open | A text file in the Files view |
| Open at a line | A problem in the Check Format sheet |
| Save, close | Header of the editor, ⌘S |
| Find, comment, go to line, suggestions, zoom | Editor menu |
| Theme, font size and helpers | Settings › Editor |

The Editor menu works only while an editor is open, so its shortcuts take no keys from other views.

## Who does what

| Type | File | Role |
|---|---|---|
| `FileEditorView` | `Files/FileEditorView.swift` | Header, text, status bar, and the questions before closing. |
| `EditorDocument` | `Files/EditorDocument.swift` | One open file: loading, unsaved state, cursor, saving. |
| `CodeTextView` | `Files/CodeTextView.swift` | Puts STTextView into SwiftUI. |
| `EditorTextView` | `Files/Editor/EditorTextView.swift` | Keys and menu actions. |
| `EditorAssistController` | `Files/Editor/EditorAssistController.swift` | Shows suggestions, the hover card and the marks. |
| `SuggestionViewController` | `Files/Editor/SuggestionList.swift` | The list of suggestions. |
| `SyntaxHighlightPlugin`, `IniHighlightPlugin` | `Files/` | Colors. |
| `CompletionEngine` | `MCVectorEditorKit` | Finds and sorts suggestions. |
| `DocumentAnalyzer` | `MCVectorEditorKit` | Finds the key under the pointer. |
| `Validator` | `MCVectorEditorKit` | Finds wrong values. |
| `SchemaStore` | `MCVectorEditorKit` | Loads the schemas and picks the one for a file. |
| `EditCommands` | `MCVectorEditorKit` | Indents lines and turns comments on and off. |

`MCVectorEditorKit` has no views and no access to files. It gets text and returns results.

## Opening and saving

```mermaid
flowchart TD
    save[Save] --> read[Read the file on disk again]
    read --> same{Changed since it was opened?}
    same -- no --> write[Write a new file and swap it in]
    same -- yes --> ask{Ask the user}
    ask -- overwrite --> write
    ask -- reload --> reload[Show the text from disk]
    ask -- cancel --> keep[Keep editing]
```

- **BOM and line endings stay** as they were. The status bar shows both.
- **A failed save loses nothing.** The text stays and counts as unsaved.
- **If the assistant changed the open file**, the editor shows the new text. With unsaved changes it keeps them and asks when saving.
- **Closing with unsaved changes asks first.** The same question comes before changing the view or server and before quitting. See [APP_LIFECYCLE.md](APP_LIFECYCLE.md).

## Suggestions

- **The list opens** while typing, on ⌃Space, and a moment after the cursor is placed on a value that has known choices.
- **It offers** keys that fit at the cursor, and allowed values.
- **In YAML and JSON**, keys that are already there are left out.
- **Matching is loose:** the letters only have to appear in the right order. Better matches come first.
- **After choosing a key**, its values are offered right away.
- **The rest of the best match** appears dimmed after the cursor, and Tab accepts it.

Completion knows `.properties`, YAML, TOML and JSON. For a file without a schema it offers the words of the document.

## Hover card

Resting the pointer on a key shows its description, type, default value and range. The descriptions are in the schemas, in English and Japanese. If the value is wrong, the card also says why.

## Wrong values

`Validator` reports four kinds of problem: a wrong type, a number out of range, a value that is not allowed, and a key that appears twice. They are underlined, and a short message follows the line.

- **The check runs shortly after typing stops.**
- **A value that is being typed is not marked.** The mark appears when the cursor leaves it.
- **Problems never prevent saving.**

Errors in the syntax of a whole file are found by Check Format, see [FILES.md](FILES.md#check-format).

## Config schemas

A schema describes one file of a server: its keys, types, defaults, limits and descriptions. They are JSON files in `native/Resources/ConfigSchemas/`, and `SCHEMA.md` there describes the format.

- **The choice depends on the path, the software and the Minecraft version.** Keys have the versions in which they exist.
- **Related software shares schemas.** `ServerSoftware.id(for:)` uses Paper's for Purpur, Forge's for NeoForge, and Spigot's for CraftBukkit.
- **Every schema names its sources.** Values that the source does not give stay empty.
- **The Properties view uses the schema of `server.properties` too.** See [SERVER_SETTINGS.md](SERVER_SETTINGS.md).

To add a file, add its schema to the folder. No Swift code has to change.

## Colors and themes

- **Most languages** are colored by tree-sitter. `EditorLanguage.detect` picks the language from the file extension.
- **Files with `key=value` lines** are colored by `IniHighlightPlugin`.
- **A file without a grammar opens as plain text**, and so does one whose grammar cannot be loaded.
- **Themes** are JSON files in `native/Resources/EditorThemes/`, with colors for light, dark or both. A theme with both follows the system.

## Settings

`EditorSettings` keeps them in `UserDefaults`, because only the Native edition has them.

| Setting | Key | At first |
|---|---|---|
| Theme | `editor.theme` | Xcode |
| Font size | `editor.fontSize` | 13, from 9 to 28 |
| Wrap lines | `editor.wrapLines` | Off |
| Show invisible characters | `editor.showInvisibles` | Off |
| Suggest while typing | `editor.suggestWhileTyping` | On |
| Inline suggestion | `editor.inlineSuggestions` | On |

## Limits

| What | Value | Where |
|---|---|---|
| Largest file | 5 MiB | `EditorDocument.maxEditableBytes` |
| Encoding | UTF-8 | `read_text_document` in the core |
| Suggestions in the list | 200 | `completionItems()` |
| Wait before the check | 0.35 seconds | `textDidChange(inserted:)` |
| Wait before the hover card | 0.45 seconds | `mouseMoved(in:event:)` |

## Rules to keep

- **Read the text from the text view** (`EditorDocument.currentText`), which makes no copy. A large file would otherwise be copied on every key press.
- **Keep `CodeTextView.sizeThatFits` at the offered size.** Otherwise SwiftUI asks the text view, whose size changes during layout, and the window never settles.
- **Color with rendering attributes only.** They change the drawing and not the layout.
- **Do not put the grammars' files into SwiftPM resource bundles.** In a signed app they cannot be where `Bundle.module` looks, so `build.sh` copies them into the app's resources.
- **Put new logic into `MCVectorEditorKit`** if it needs no view. It can then be tested with plain text.

## Tests

| What | Where |
|---|---|
| Suggestions, positions, checks, schemas | `native/Tests/MCVectorEditorKitTests/` |
| Opening, saving, files changed by others | `native/Tests/MCVectorTests/Files/EditorDocumentTests.swift`, `EditorDocumentChangedFileTests.swift` |
| Editor parts of the app | `native/Tests/MCVectorTests/Files/Editor/` |
| In the running app | `VERIFY-editor`, `VERIFY-changed-file`, `VERIFY-close-unsaved`, see [CAPTURES.md](CAPTURES.md) |

Run the logic alone with `native/test.sh --swift-only --filter MCVectorEditorKitTests`.

Related: [FILES.md](FILES.md), [SERVER_SETTINGS.md](SERVER_SETTINGS.md), [SETTINGS.md](SETTINGS.md), [LOCALIZATION.md](LOCALIZATION.md).
