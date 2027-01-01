#!/usr/bin/env python3
"""Check the repository's Markdown documents.

Links, heading anchors, images, the repository paths that the text names, and
whether each guide has the same headings and images in both languages.
The Markdown parsing comes from GlassKit's scripts/docs/docs.py.

    python3 scripts/docs/docs.py check [file ...]
    python3 scripts/docs/docs.py generate    # lists made from the code
"""

from __future__ import annotations

import argparse
import html
import re
import subprocess
import sys
import unicodedata
from collections import Counter
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Set, Tuple
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parents[2]
# Read without arguments: every document in docs/ and the pages that link to them.
PAGES = ("README.md", "README.ja.md", "CONTRIBUTING.md", "native/README.md")
SOURCE_SUFFIXES = (
    ".css", ".js", ".json", ".md", ".mjs", ".py", ".rs", ".sh", ".swift", ".toml", ".ts", ".tsx", ".yml",
)

# Names that the documents may use although git does not know them: files that
# the app or a build makes, and the example of a file name.
MADE_LATER = {
    "config.json", "instance-lock.owner.json", "journal.json", "latest.json",
    "native/Packages", "src-tauri/target/release/bundle", "velocity.toml", "Foo+Bar.swift", "Foo+BarTests.swift",
}

ERRORS = "crates/mcvector-core/src/error.rs"
TOOLS = "native/Sources/MCVectorAssistant/Tools/MCVectorTools.swift"
PERMISSIONS = "native/Sources/AIAssistantCore/Providers/MCPProviderConfig.swift"
PERMISSION_LABELS = {
    "auto": "Automatic", "approve": "Ask", "alwaysConfirm": "Ask every time", "forbidden": "Never",
}

_ATX_HEADING = re.compile(r"^ {0,3}(#{1,6})(?:[ \t]+(.*)|[ \t]*)$")
_SETEXT_HEADING = re.compile(r"^ {0,3}(=+|-+)[ \t]*$")
_REFERENCE_DEF = re.compile(r"^\s{0,3}\[([^\]]+)\]:\s*(?:<([^>]+)>|(\S+))(?:\s+.+)?\s*$")
_REFERENCE_LINK = re.compile(r"(!?)\[((?:\\.|[^\]])+)\](?:\[([^\]]*)\])?(?!\s*\()")
_HTML_IMAGE = re.compile(r"<img\b[^>]*?\bsrc\s*=\s*(?:\"([^\"]+)\"|'([^']+)'|([^\s>]+))", re.I)
_HTML_LINK = re.compile(r"""<a\b[^>]*?\bhref\s*=\s*(?:"([^"]+)"|'([^']+)'|([^\s>]+))""", re.I)
_HTML_ID = re.compile(r"\b(?:id|name)\s*=\s*(?:\"([^\"]+)\"|'([^']+)'|([^\s>]+))", re.I)
_INLINE_CODE = re.compile(r"(?<!`)`([^`\n]+)`(?!`)")


def github_slug(text: str) -> str:
    """Return the base heading ID used by GitHub, including for Japanese text."""
    value = html.unescape(text)
    value = re.sub(r"<[^>]*>", "", value)
    value = re.sub(r"!\[([^\]]*)\]\([^)]*\)", r"\1", value)
    value = re.sub(r"\[([^\]]+)\]\([^)]*\)", r"\1", value)
    value = re.sub(r"\[([^\]]+)\]\[[^\]]*\]", r"\1", value)
    value = value.replace("`", "")
    value = unicodedata.normalize("NFC", value).lower().strip()

    pieces: List[str] = []
    for char in value:
        category = unicodedata.category(char)
        if char.isspace():
            pieces.append("-")
        elif char in "-_" or not category.startswith(("P", "S")):
            pieces.append(char)
    return "".join(pieces)


def _fence_open(line: str) -> Optional[Tuple[str, int, str]]:
    match = re.match(r"^ {0,3}(`{3,}|~{3,})(.*)$", line)
    if not match:
        return None
    fence = match.group(1)
    info = match.group(2).strip()
    if fence[0] == "`" and "`" in info:
        return None
    return fence[0], len(fence), info


def _fence_close(line: str, char: str, length: int) -> bool:
    match = re.match(r"^ {0,3}(`+|~+)[ \t]*$", line)
    return bool(match and match.group(1)[0] == char and len(match.group(1)) >= length)


def _fence_mask(lines: Sequence[str]) -> List[bool]:
    mask = [False] * len(lines)
    active: Optional[Tuple[str, int]] = None
    for index, line in enumerate(lines):
        line = re.sub(r"^(?: {0,3}>[ \t]?)+", "", line)
        if active is None:
            opened = _fence_open(line)
            if opened:
                active = (opened[0], opened[1])
                mask[index] = True
        else:
            mask[index] = True
            if _fence_close(line, active[0], active[1]):
                active = None
    return mask


def _heading_text(raw: str) -> str:
    value = re.sub(r"\s+#+\s*$", "", raw).strip()
    value = re.sub(r"`([^`]*)`", r"\1", value)
    value = re.sub(r"!\[([^\]]*)\]\([^)]*\)", r"\1", value)
    value = re.sub(r"\[([^\]]+)\]\([^)]*\)", r"\1", value)
    value = re.sub(r"<[^>]*>", "", value)
    return html.unescape(value)


def _headings(lines: Sequence[str]) -> List[Tuple[int, str]]:
    fenced = _fence_mask(lines)
    result: List[Tuple[int, str]] = []
    for index, line in enumerate(lines):
        if fenced[index]:
            continue
        match = _ATX_HEADING.match(line)
        if match:
            result.append((len(match.group(1)), _heading_text(match.group(2) or "")))
            continue
        setext = _SETEXT_HEADING.match(line)
        if setext and index > 0 and not fenced[index - 1] and lines[index - 1].strip():
            if not _ATX_HEADING.match(lines[index - 1]):
                result.append((1 if setext.group(1).startswith("=") else 2,
                               _heading_text(lines[index - 1])))
    return result


def _heading_ids(headings: Sequence[Tuple[int, str]]) -> List[str]:
    used: Set[str] = set()
    output: List[str] = []
    for _, text in headings:
        base = github_slug(text)
        candidate = base
        suffix = 0
        while candidate in used:
            suffix += 1
            candidate = f"{base}-{suffix}"
        used.add(candidate)
        output.append(candidate)
    return output


def _markdown_links(lines: Sequence[str]) -> List[Tuple[bool, str]]:
    fenced = _fence_mask(lines)
    definitions: Dict[str, str] = {}
    visible: List[Tuple[int, str]] = []
    for index, line in enumerate(lines):
        if fenced[index]:
            continue
        definition = _REFERENCE_DEF.match(line)
        if definition:
            definitions[definition.group(1).strip().casefold()] = (
                definition.group(2) or definition.group(3)
            )
            continue
        visible.append((index, line))

    events: List[Tuple[int, int, int, bool, str]] = []
    sequence = 0
    for line_number, line in visible:
        masked = re.sub(r"`+[^`]*`+", "", line)
        inline_links = _inline_markdown_links(masked)
        inline_spans = [(start, end) for start, end, _, _ in inline_links]
        for start, _, is_image, destination in inline_links:
            events.append((line_number, start, sequence, is_image, destination))
            sequence += 1

        for match in _REFERENCE_LINK.finditer(masked):
            if any(start <= match.start() < end for start, end in inline_spans):
                continue
            label = match.group(3) if match.group(3) is not None else match.group(2)
            key = (label or match.group(2)).strip().casefold()
            if key in definitions:
                events.append((line_number, match.start(), sequence,
                               bool(match.group(1)), definitions[key]))
                sequence += 1

        for pattern, is_image in ((_HTML_IMAGE, True), (_HTML_LINK, False)):
            for match in pattern.finditer(masked):
                events.append((line_number, match.start(), sequence, is_image,
                               next(value for value in match.groups() if value is not None)))
                sequence += 1
    events.sort(key=lambda event: (event[0], event[1], event[2]))
    return [(is_image, destination) for _, _, _, is_image, destination in events]


def _inline_markdown_links(line: str) -> List[Tuple[int, int, bool, str]]:
    """Scan inline links with balanced parentheses and nested image labels."""
    links: List[Tuple[int, int, bool, str]] = []
    index = 0
    while index < len(line):
        image = line.startswith("![", index)
        if not image and index > 0 and line[index - 1] == "!":
            index += 1
            continue
        opening = index + 1 if image else index
        if line[opening:opening + 1] != "[":
            index += 1
            continue
        label_end = opening + 1
        bracket_depth = 1
        while label_end < len(line) and bracket_depth:
            if line[label_end] == "\\":
                label_end += 2
                continue
            if line[label_end] == "[":
                bracket_depth += 1
            elif line[label_end] == "]":
                bracket_depth -= 1
            label_end += 1
        if bracket_depth or label_end >= len(line) or line[label_end] != "(":
            index += 1
            continue
        cursor = label_end + 1
        while cursor < len(line) and line[cursor].isspace():
            cursor += 1
        if cursor < len(line) and line[cursor] == "<":
            destination_start = cursor + 1
            cursor += 1
            while cursor < len(line):
                if line[cursor] == "\\":
                    cursor += 2
                elif line[cursor] == ">":
                    break
                else:
                    cursor += 1
            destination = line[destination_start:cursor]
        else:
            destination_start = cursor
            paren_depth = 0
            while cursor < len(line):
                char = line[cursor]
                if char == "\\":
                    cursor += 2
                    continue
                if char == "(":
                    paren_depth += 1
                elif char == ")":
                    if paren_depth == 0:
                        break
                    paren_depth -= 1
                elif char.isspace() and paren_depth == 0:
                    break
                cursor += 1
            destination = line[destination_start:cursor]
        if destination:
            destination = destination.replace(r"\(", "(").replace(r"\)", ")")
            links.append((index, cursor, image, destination))
        index += 1
    return links


def _explicit_ids(lines: Sequence[str]) -> List[str]:
    fenced = _fence_mask(lines)
    values: List[str] = []
    for index, line in enumerate(lines):
        if fenced[index]:
            continue
        for match in _HTML_ID.finditer(line):
            values.append(next(value for value in match.groups() if value is not None))
    return values


def _tracked_files(root: Path) -> List[str]:
    """Files git knows or would add, so build output never makes a path valid."""
    output = subprocess.run(
        ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
        cwd=root, check=True, capture_output=True,
    ).stdout.decode("utf-8")
    return [name for name in output.split("\0") if name and (root / name).is_file()]


def _document_files(root: Path) -> List[Path]:
    files = set((root / "docs").rglob("*.md"))
    files.update(root / page for page in PAGES if (root / page).is_file())
    return sorted(files)


def _named_paths(lines: Sequence[str]) -> List[Tuple[int, str]]:
    """Inline code outside fences, with its line number."""
    fenced = _fence_mask(lines)
    return [
        (index + 1, match.group(1).strip())
        for index, line in enumerate(lines) if not fenced[index]
        for match in _INLINE_CODE.finditer(line)
    ]


def path_problem(text: str, tracked: Set[str], folders: Set[str], names: Set[str]) -> Optional[str]:
    """Why `text` names a file or folder that is not in the repository.

    Only text that is clearly a path counts: one under a top-level folder, or a
    source file name on its own. Placeholders, globs and ignored folders do not.
    """
    if re.search(r"[\s<>*{}$…:\"']", text) or "/.build" in text:
        return None
    path = text.rstrip("/")
    if path in MADE_LATER:
        return None
    if "/" in path:
        if path.split("/", 1)[0] not in folders:
            return None
        return None if path in tracked or path in folders else f"no such path {text}"
    if path.endswith(SOURCE_SUFFIXES) and not path.startswith("."):
        return None if path in names else f"no such file {text}"
    return None


def error_codes(root: Path) -> str:
    """Every code of the core with the comment on its enum case."""
    source = (root / ERRORS).read_text("utf-8")
    cases = source[source.index("pub enum CoreErrorCode {"):]
    cases = cases[:cases.index("\n}")]
    codes = dict(re.findall(r'Self::(\w+) =>\s*\{?\s*"([a-z_]+\.[a-z_]+)"', source))
    rows = ["| Code | Meaning |", "|---|---|"]
    for comment, name in re.findall(r"((?:    ///.*\n)+)    (\w+),", cases):
        meaning = " ".join(line.strip()[3:].strip() for line in comment.splitlines())
        rows.append(f"| `{codes[name]}` | {meaning} |")
    if len(rows) - 2 != len(re.findall(r"^    \w+,$", cases, re.M)):
        raise ValueError(f"{ERRORS}: a code has no comment")
    return "\n".join(rows)


def assistant_tools(root: Path) -> str:
    """Every tool of the assistant with its description and its first permission."""
    source = (root / TOOLS).read_text("utf-8")
    text = r'((?:"(?:\\.|[^"\\])*"\s*\+?\s*)+)'
    described = re.findall(r'(?:name: |tool\(\s*|serverControl\(\s*)"([a-z_]+)",\s*(?:description: )?' + text, source)
    names = [name for name, _ in described]
    order = re.findall(r'"([a-z_]+)"', source[source.index("static let toolNames"):].split("+ managementNames", 1)[0])
    managed = [name for name in names if name not in order and name != "create_server"]
    descriptions = {
        name: "".join(re.findall(r'"((?:\\.|[^"\\])*)"', value)).replace('\\"', '"') for name, value in described
    }
    body = (root / PERMISSIONS).read_text("utf-8").split("func defaultPermission", 1)[1].split("default:", 1)[0]
    permissions = {
        name: value
        for block, value in re.findall(r"case (.*?):\s*\.(\w+)", body, re.S)
        for name in re.findall(r'"([a-z_]+)"', block)
    }
    rows = ["| Tool | What it does | Permission at first |", "|---|---|---|"]
    for name in order + managed + ["create_server"]:
        label = PERMISSION_LABELS[permissions.get(name, "forbidden")]
        rows.append(f"| `{name}` | {descriptions[name]} | {label} |")
    return "\n".join(rows)


GENERATED = {
    "docs/CORE.md": ("core-error-codes", error_codes),
    "docs/ASSISTANT.md": ("assistant-tools", assistant_tools),
}


def with_generated_list(root: Path, page: str) -> str:
    """The page's text with its list as the code has it now."""
    marker, make = GENERATED[page]
    before, rest = (root / page).read_text("utf-8").split(f"<!-- generated:{marker} -->\n", 1)
    after = rest.split("<!-- /generated -->", 1)[1]
    return f"{before}<!-- generated:{marker} -->\n{make(root)}\n<!-- /generated -->{after}"


def _shape(path: Path, language: str) -> Tuple[List[int], List[str]]:
    """The levels of a guide's headings, and its images without their language."""
    lines = path.read_text("utf-8").splitlines()
    images = [target.split("images/", 1)[-1] for is_image, target in _markdown_links(lines) if is_image]
    return (
        [level for level, _ in _headings(lines)],
        [name.replace(f"/{language}/", "/<language>/") for name in images],
    )


def translation_problems(root: Path) -> List[str]:
    """Guides that are missing in a language, or whose headings or images differ."""
    english, japanese = root / "docs/guide", root / "docs/ja/guide"
    problems: List[str] = []
    for name in sorted({path.name for folder in (english, japanese) for path in folder.glob("*.md")}):
        missing = [folder for folder in (english, japanese) if not (folder / name).is_file()]
        if missing:
            problems.append(f"{(missing[0] / name).relative_to(root).as_posix()}: missing translation")
            continue
        (levels, images), (ja_levels, ja_images) = _shape(english / name, "en"), _shape(japanese / name, "ja")
        if levels != ja_levels:
            problems.append(f"docs/ja/guide/{name}: its headings do not match docs/guide/{name}")
        if images != ja_images:
            problems.append(f"docs/ja/guide/{name}: its images do not match docs/guide/{name}")
    return problems


def check(root: Path, files: Sequence[Path]) -> List[str]:
    root = root.resolve()
    problems: List[str] = []
    tracked = set(_tracked_files(root))
    folders = {parent.as_posix() for name in tracked for parent in Path(name).parents} - {"."}
    names = {name.rsplit("/", 1)[-1] for name in tracked}
    ids: Dict[Path, Set[str]] = {}

    def ids_of(path: Path) -> Set[str]:
        if path not in ids:
            lines = path.read_text("utf-8").splitlines()
            ids[path] = set(_heading_ids(_headings(lines))) | set(_explicit_ids(lines))
        return ids[path]

    used_images: Set[Path] = set()
    for file in files:
        file = file.resolve()
        label = file.relative_to(root).as_posix()
        lines = file.read_text("utf-8").splitlines()
        written = _heading_ids(_headings(lines)) + _explicit_ids(lines)
        for name, count in Counter(written).items():
            if count > 1:
                problems.append(f"{label}: duplicate id #{name}")
        for is_image, destination in _markdown_links(lines):
            parsed = urlsplit(html.unescape(destination.strip()))
            if parsed.scheme or parsed.netloc:
                continue
            target = (file.parent / unquote(parsed.path)).resolve() if parsed.path else file
            kind = "image" if is_image else "link"
            if not target.exists():
                problems.append(f"{label}: broken {kind} {destination}")
                continue
            if is_image:
                used_images.add(target)
            fragment = unquote(parsed.fragment)
            page = target / "README.md" if target.is_dir() else target
            if fragment and page.suffix == ".md" and page.is_file() and fragment not in ids_of(page):
                problems.append(f"{label}: broken anchor {destination}")
        for line, text in _named_paths(lines):
            problem = path_problem(text, tracked, folders, names)
            if problem:
                problems.append(f"{label}:{line}: {problem}")

    images = root / "docs" / "images"
    if images.is_dir() and {path.resolve() for path in _document_files(root)} <= {f.resolve() for f in files}:
        for path in sorted(images.rglob("*")):
            if path.is_file() and not path.name.startswith(".") and path.resolve() not in used_images:
                problems.append(f"unused image {path.relative_to(root).as_posix()}")
    return problems + translation_problems(root)


def main(argv: Optional[Sequence[str]] = None, root: Path = ROOT) -> int:
    parser = argparse.ArgumentParser(description="Check the repository's documents.")
    parser.add_argument("command", choices=["check", "generate"])
    parser.add_argument("files", nargs="*", type=Path, help="only these documents")
    arguments = parser.parse_args(argv)
    if arguments.command == "generate":
        for page in GENERATED:
            (root / page).write_text(with_generated_list(root, page), "utf-8")
        return 0
    files = [path.resolve() for path in arguments.files] or _document_files(root)
    problems = check(root, files)
    for page in GENERATED:
        if root / page in files and with_generated_list(root, page) != (root / page).read_text("utf-8"):
            problems.append(f"{page}: its list is out of date, run: bun run docs:generate")
    for problem in problems:
        print(problem, file=sys.stderr)
    print(f"{len(files)} documents, {len(problems)} problems")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
