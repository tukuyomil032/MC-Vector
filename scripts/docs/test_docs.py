#!/usr/bin/env python3
"""Tests of the document check: python3 scripts/docs/test_docs.py"""

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import docs  # noqa: E402


class CheckTests(unittest.TestCase):
    def setUp(self) -> None:
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name).resolve()
        subprocess.run(["git", "init", "-q"], cwd=self.root, check=True)
        self.write("src/Thing.swift", "struct Thing {}\n")
        self.write("docs/OTHER.md", "# Other\n\n## Two words\n")

    def write(self, name: str, text: str) -> None:
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, "utf-8")

    def problems(self, text: str) -> list:
        self.write("docs/PAGE.md", text)
        return docs.check(self.root, docs._document_files(self.root))

    def test_valid_page_has_no_problems(self) -> None:
        text = "# Page\n\n[a](OTHER.md#two-words) [b](#page) [c](../src) `src/Thing.swift` `src/` `Thing.swift`\n"
        self.assertEqual(self.problems(text), [])

    def test_broken_link_anchor_and_image(self) -> None:
        text = "# Page\n\n[a](MISSING.md) [b](OTHER.md#missing) ![c](images/missing.png)\n"
        self.assertEqual(self.problems(text), [
            "docs/PAGE.md: broken link MISSING.md",
            "docs/PAGE.md: broken anchor OTHER.md#missing",
            "docs/PAGE.md: broken image images/missing.png",
        ])

    def test_named_path_must_exist(self) -> None:
        self.assertEqual(self.problems("# Page\n\n`src/Gone.swift`\n`Gone.swift`\n"), [
            "docs/PAGE.md:3: no such path src/Gone.swift",
            "docs/PAGE.md:4: no such file Gone.swift",
        ])

    def test_text_that_is_not_a_repository_path_is_ignored(self) -> None:
        text = "# Page\n\n`servers/<uuid>/eula.txt` `src/*.swift` `server.properties` `and/or` `src/.build/x`\n"
        self.assertEqual(self.problems(text), [])

    def test_ignored_files_do_not_count(self) -> None:
        self.write(".gitignore", "src/Made.swift\n")
        self.write("src/Made.swift", "")
        self.assertEqual(self.problems("# Page\n\n`src/Made.swift`\n"), ["docs/PAGE.md:3: no such path src/Made.swift"])

    def test_code_blocks_are_ignored(self) -> None:
        self.assertEqual(self.problems("# Page\n\n```md\n[a](MISSING.md) `src/Gone.swift`\n```\n"), [])

    def test_unused_image(self) -> None:
        self.write("docs/images/used.png", "x")
        self.write("docs/images/unused.png", "x")
        self.assertEqual(self.problems("# Page\n\n![a](images/used.png)\n"), ["unused image docs/images/unused.png"])

    def test_duplicate_id(self) -> None:
        self.assertEqual(
            self.problems('# Page\n\n<a id="page"></a>\n'), ["docs/PAGE.md: duplicate id #page"])


class TranslationTests(unittest.TestCase):
    setUp = CheckTests.setUp
    write = CheckTests.write

    def guides(self, english: str, japanese: str) -> list:
        self.write("docs/guide/a.md", english)
        self.write("docs/ja/guide/a.md", japanese)
        return docs.translation_problems(self.root)

    def test_same_headings_and_images(self) -> None:
        self.assertEqual(self.guides(
            "# A\n\n## B\n\n![x](../images/guide/en/x.webp)\n",
            "# あ\n\n## い\n\n<img src=\"../../images/guide/ja/x.webp\" alt=\"x\">\n"), [])

    def test_different_headings(self) -> None:
        self.assertEqual(self.guides("# A\n\n## B\n", "# あ\n"),
                         ["docs/ja/guide/a.md: its headings do not match docs/guide/a.md"])

    def test_picture_of_the_other_language(self) -> None:
        self.assertEqual(self.guides("# A\n\n![x](../images/guide/en/x.webp)\n",
                                     "# あ\n\n![x](../../images/guide/en/x.webp)\n"),
                         ["docs/ja/guide/a.md: its images do not match docs/guide/a.md"])

    def test_missing_translation(self) -> None:
        self.write("docs/guide/a.md", "# A\n")
        self.assertEqual(docs.translation_problems(self.root), ["docs/ja/guide/a.md: missing translation"])


class GeneratedListTests(unittest.TestCase):
    """The lists that come from this repository's own sources."""

    def test_every_error_code_is_listed(self) -> None:
        source = (docs.ROOT / docs.ERRORS).read_text("utf-8")
        listed = docs.error_codes(docs.ROOT).count("\n| `")
        every = source[source.index("ALL: &"):].split("];", 1)[0].count("CoreErrorCode::")
        self.assertEqual(listed, every)

    def test_every_tool_is_listed_with_its_permission(self) -> None:
        rows = docs.assistant_tools(docs.ROOT).splitlines()[2:]
        self.assertTrue(rows[0].startswith("| `get_server_properties` |"))
        self.assertTrue(rows[-1].startswith("| `create_server` |"))
        self.assertIn("| `delete_server` | Delete the conversation's server and its managed files. | Never |", rows)
        self.assertEqual(len(rows), len({row.split("`")[1] for row in rows}))

    def test_names_made_by_the_app_are_allowed(self) -> None:
        self.assertIsNone(docs.path_problem("config.json", set(), set(), set()))

if __name__ == "__main__":
    unittest.main()
