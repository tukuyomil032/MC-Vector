import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import process from 'node:process';
import { fileURLToPath } from 'node:url';
import { compareVersions, normalizeVersion, releaseTag } from './release-version.mjs';

const SCRIPT_DIRECTORY = path.dirname(fileURLToPath(import.meta.url));
const REPOSITORY_ROOT = path.resolve(SCRIPT_DIRECTORY, '..');
const CHANGELOG_PATHS = {
  tauri: path.join(REPOSITORY_ROOT, 'CHANGELOG.md'),
  swift: path.join(REPOSITORY_ROOT, 'native', 'CHANGELOG.md'),
};
const USER_FACING_SECTIONS = ['Breaking Changes', 'Features', 'Bug Fixes', 'Performance'];
const SECTION_ORDER = [...USER_FACING_SECTIONS, 'Maintenance', 'Other Changes'];
const CONVENTIONAL_COMMIT =
  /^(?<type>[a-z][a-z0-9-]*)(?:\((?<scope>[^)]+)\))?(?<breaking>!)?:\s*(?<subject>.+)$/i;
const MAINTENANCE_TYPES = new Set([
  'build',
  'chore',
  'ci',
  'docs',
  'ref',
  'refactor',
  'style',
  'test',
]);
const MALFORMED_MESSAGE_ARGUMENT = /\s+-m\s+["']/g;
const MANUAL_COMMIT_SUMMARIES = new Map([
  [
    '3f8e0853c7923dd26f91e39a911ad9505913ac60',
    'use pnpm exec portless in Makefile/justfile setup and update docs',
  ],
]);
const LEGACY_RELEASE_SUPPLEMENTS = new Map([
  [
    'v1.1.3',
    new Map([['Bug Fixes', ['hotfix failed updater checks reported in v1.1.1 and v1.1.2']]]),
  ],
  [
    'v1.1.1',
    new Map([['Features', ['add theme setting', 'improve app updates and automatic updates']]]),
  ],
  [
    'v1.1.0',
    new Map([
      [
        'Features',
        [
          'improve security and user interface',
          'add configurable properties tab',
          'add console warning and error colors',
          'add keyboard shortcuts',
        ],
      ],
    ]),
  ],
]);
// These historical tags were published from sibling commits; preserve their known release order.
const HISTORICAL_DIVERGED_RELEASE_PAIRS = new Set(['v2.0.1..v2.0.2']);

function fail(message) {
  throw new Error(message);
}

function runGit(args) {
  const result = spawnSync('git', args, {
    cwd: REPOSITORY_ROOT,
    encoding: 'utf8',
    maxBuffer: 16 * 1024 * 1024,
  });
  if (result.error) fail(`Unable to run git ${args[0]}: ${result.error.message}`);
  if (result.status !== 0) {
    const detail = result.stderr.trim();
    fail(`git ${args.join(' ')} failed${detail ? `: ${detail}` : '.'}`);
  }
  return result.stdout;
}

function escapeMarkdown(value) {
  return value.replace(/[\\`*_<>|]|\[|\]/g, '\\$&').trim();
}

function startsHtmlComment(value, index) {
  return (
    value[index] === '<' &&
    value[index + 1] === '!' &&
    value[index + 2] === '-' &&
    value[index + 3] === '-'
  );
}

function htmlCommentCloseLength(value, index) {
  if (value[index] !== '-' || value[index + 1] !== '-') return 0;
  if (value[index + 2] === '>') return 3;
  if (value[index + 2] === '!' && value[index + 3] === '>') return 4;
  return 0;
}

function stripHtmlCommentsPass(value) {
  const output = [];
  let index = 0;

  while (index < value.length) {
    // This malformed prefix can overlap the actual opener and become visible after stripping.
    if (value[index] === '<' && value[index + 1] === '!' && startsHtmlComment(value, index + 2)) {
      index += 2;
      continue;
    }

    if (startsHtmlComment(value, index)) {
      index += 4;
      while (index < value.length && htmlCommentCloseLength(value, index) === 0) index++;
      if (index < value.length) index += htmlCommentCloseLength(value, index);
      continue;
    }

    const closeLength = htmlCommentCloseLength(value, index);
    if (closeLength > 0) {
      index += closeLength;
      continue;
    }

    output.push(value[index]);
    index++;
  }

  return output.join('');
}

function stripHtmlComments(value) {
  let result = value;
  while (true) {
    const cleaned = stripHtmlCommentsPass(result);
    if (cleaned === result) return result;
    result = cleaned;
  }
}

function assertSafeCommitSubject(commit) {
  if (MANUAL_COMMIT_SUMMARIES.has(commit.hash)) return;
  const fragments = [...commit.subject.matchAll(MALFORMED_MESSAGE_ARGUMENT)];
  if (fragments.length >= 2) {
    fail(`Malformed commit subject contains repeated shell message arguments: ${commit.hash}.`);
  }
}

function isReleaseAutomation(subject) {
  if (/^merge\s+(?:pull request|branch|remote-tracking branch)\b/i.test(subject.trim())) {
    return true;
  }
  const conventional = CONVENTIONAL_COMMIT.exec(subject.trim());
  if (
    conventional?.groups?.type?.toLowerCase() === 'chore' &&
    conventional.groups.scope === 'release'
  ) {
    return true;
  }
  return /^(?:chore(?::|\([^)]*\):)\s*)?(?:prepare\s+release|release(?:\s|:)|bump(?:ing)?\s+version|version\s+bump|update\s+version(?:\s|$)|release-please\b)/i.test(
    subject.trim(),
  );
}

function parseGitLog(range) {
  const args = ['log', '--no-merges', '--format=%H%x1f%s%x1f%b%x1e'];
  if (range) args.push(range);
  const output = runGit(args);
  return output
    .split('\x1e')
    .map((record) => record.trim())
    .filter(Boolean)
    .map((record) => {
      const [hash, subject, ...bodyLines] = record.split('\x1f');
      return { body: bodyLines.join('\x1f').trim(), hash, subject: subject.trim() };
    });
}

function parseGitPaths(range) {
  const args = ['log', '--no-merges', '--format=%H%x1e', '--name-only'];
  if (range) args.push(range);
  const pathsByCommit = new Map();
  let currentHash;

  for (const line of runGit(args).split(/\r?\n/)) {
    const headerEnd = line.indexOf('\x1e');
    if (headerEnd !== -1) {
      currentHash = line.slice(0, headerEnd).trim();
      if (!currentHash) continue;
      pathsByCommit.set(currentHash, []);
      const firstPath = line.slice(headerEnd + 1).trim();
      if (firstPath) pathsByCommit.get(currentHash).push(firstPath);
      continue;
    }

    if (currentHash && line) pathsByCommit.get(currentHash).push(line);
  }

  return pathsByCommit;
}

function includesEditionPath(paths, edition) {
  const hasSharedCore = paths.some(
    (file) => file.startsWith('crates/mcvector-core/') || file.startsWith('crates/mcvector-ffi/'),
  );
  if (edition === 'swift') {
    return hasSharedCore || paths.some((file) => file.startsWith('native/'));
  }
  return hasSharedCore || paths.some((file) => !file.startsWith('native/'));
}

function classifyCommit(commit) {
  if (isReleaseAutomation(commit.subject)) return null;
  assertSafeCommitSubject(commit);

  const conventional = CONVENTIONAL_COMMIT.exec(commit.subject);
  const breakingFooter = /^BREAKING CHANGE:\s*(.+)$/im.exec(commit.body)?.[1]?.trim();
  const isBreaking = Boolean(conventional?.groups?.breaking || breakingFooter);
  const type = conventional?.groups?.type?.toLowerCase();
  let section = 'Other Changes';
  if (isBreaking) section = 'Breaking Changes';
  else if (type === 'feat') section = 'Features';
  else if (type === 'fix') section = 'Bug Fixes';
  else if (type === 'perf') section = 'Performance';
  else if (type && MAINTENANCE_TYPES.has(type)) section = 'Maintenance';

  let summary =
    MANUAL_COMMIT_SUMMARIES.get(commit.hash) ?? conventional?.groups?.subject ?? commit.subject;
  if (isBreaking && breakingFooter) summary = breakingFooter;
  if (!summary) summary = commit.subject;
  return { section, summary };
}

function renderSection(version, range, edition = 'tauri', { excludeChangelogOnly = false } = {}) {
  const buckets = new Map(SECTION_ORDER.map((section) => [section, []]));
  const seenSummaries = new Map(SECTION_ORDER.map((section) => [section, new Set()]));
  const pathsByCommit = parseGitPaths(range);
  const changelogRelativePath = path.relative(REPOSITORY_ROOT, changelogPath(edition));
  const addEntry = (section, summary) => {
    const escapedSummary = escapeMarkdown(summary);
    if (seenSummaries.get(section).has(escapedSummary)) return;
    seenSummaries.get(section).add(escapedSummary);
    buckets.get(section).push({ section, summary: escapedSummary });
  };
  for (const commit of parseGitLog(range)) {
    const paths = pathsByCommit.get(commit.hash) ?? [];
    if (
      excludeChangelogOnly &&
      paths.length > 0 &&
      paths.every((file) => file === changelogRelativePath)
    ) {
      continue;
    }
    if (!includesEditionPath(paths, edition)) continue;
    const entry = classifyCommit(commit);
    if (entry) addEntry(entry.section, entry.summary);
  }
  for (const [section, summaries] of LEGACY_RELEASE_SUPPLEMENTS.get(releaseTag(edition, version)) ??
    []) {
    for (const summary of summaries) addEntry(section, summary);
  }

  const lines = [`## v${version}`];
  for (const section of SECTION_ORDER) {
    const entries = buckets.get(section);
    if (entries.length === 0) continue;
    lines.push('', `### ${section}`);
    for (const { summary } of entries) {
      lines.push(`- ${summary}`);
    }
  }
  return `${lines.join('\n')}\n`;
}

function changelogPath(edition = 'tauri') {
  const result = CHANGELOG_PATHS[edition];
  if (!result) fail(`Unknown release edition: ${edition}.`);
  return result;
}

function readChangelog(edition = 'tauri') {
  const target = changelogPath(edition);
  try {
    return fs.readFileSync(target, 'utf8');
  } catch (error) {
    if (error?.code === 'ENOENT') return '# Changelog\n\n';
    fail(
      `Unable to read ${path.relative(REPOSITORY_ROOT, target)}: ${error instanceof Error ? error.message : String(error)}`,
    );
  }
}

function getReleaseSection(changelog, version) {
  const heading = `## v${version}`;
  const start = changelog.split('\n').findIndex((line) => line.trim() === heading);
  if (start === -1) fail(`CHANGELOG.md does not contain ${heading}.`);
  const lines = changelog.split('\n');
  let end = start + 1;
  while (end < lines.length && !/^##\s+/.test(lines[end])) end += 1;
  return `${lines.slice(start, end).join('\n').trimEnd()}\n`;
}

function parseReleaseGroups(section) {
  const groups = [];
  let current = null;
  for (const line of section.trimEnd().split('\n').slice(1)) {
    const heading = /^###\s+(.+?)\s*$/.exec(line);
    if (heading) {
      current = { heading: heading[1], entries: [] };
      groups.push(current);
    } else if (current && line.startsWith('- ')) {
      current.entries.push(line);
    }
  }
  return groups;
}

function mergeReleaseSection(existing, delta) {
  const lines = existing.trimEnd().split('\n');
  let addedEntries = 0;

  for (const group of parseReleaseGroups(delta)) {
    const headingLine = `### ${group.heading}`;
    const headingIndex = lines.indexOf(headingLine);
    const seen = new Set();
    let nextHeadingIndex = lines.length;
    if (headingIndex !== -1) {
      for (let index = headingIndex + 1; index < lines.length; index += 1) {
        if (/^###\s+/.test(lines[index])) {
          nextHeadingIndex = index;
          break;
        }
      }
    }
    const existingLines =
      headingIndex === -1 ? [] : lines.slice(headingIndex + 1, nextHeadingIndex);
    for (const line of existingLines) {
      if (line.startsWith('- ')) seen.add(line);
    }
    const missing = group.entries.filter((entry) => {
      if (seen.has(entry)) return false;
      seen.add(entry);
      return true;
    });
    if (missing.length === 0) continue;

    addedEntries += missing.length;
    if (headingIndex !== -1) {
      let insertAt = nextHeadingIndex;
      while (insertAt > headingIndex + 1 && lines[insertAt - 1] === '') insertAt -= 1;
      lines.splice(insertAt, 0, ...missing);
      continue;
    }

    const sectionOrder = SECTION_ORDER.indexOf(group.heading);
    let insertAt = lines.length;
    if (sectionOrder !== -1) {
      for (let index = 1; index < lines.length; index += 1) {
        const heading = /^###\s+(.+?)\s*$/.exec(lines[index]);
        if (heading && SECTION_ORDER.indexOf(heading[1]) > sectionOrder) {
          insertAt = index;
          break;
        }
      }
    }
    while (insertAt > 1 && lines[insertAt - 1] === '') insertAt -= 1;
    lines.splice(insertAt, 0, '', headingLine, ...missing);
  }

  return { addedEntries, section: `${lines.join('\n').trimEnd()}\n` };
}

function filterUpdaterNotes(section) {
  const lines = section.trimEnd().split('\n');
  const result = [lines[0]];
  let include = false;
  let found = false;
  for (const line of lines.slice(1)) {
    const subsection = /^###\s+(.+?)\s*$/.exec(line);
    if (subsection) {
      include = USER_FACING_SECTIONS.includes(subsection[1]);
      if (include) {
        found = true;
        result.push('', line);
      }
      continue;
    }
    if (include) result.push(line);
  }
  return found
    ? `${result
        .join('\n')
        .replace(/\n{3,}/g, '\n\n')
        .trimEnd()}\n`
    : `${result[0]}\n`;
}

function resolveCommit(ref) {
  return runGit(['rev-parse', '--verify', `${ref}^{commit}`]).trim();
}

function isStrictAncestor(previousCommit, currentCommit) {
  const result = spawnSync('git', ['merge-base', '--is-ancestor', previousCommit, currentCommit], {
    cwd: REPOSITORY_ROOT,
    encoding: 'utf8',
  });
  if (result.error) fail(`Unable to validate commit ancestry: ${result.error.message}`);
  if (result.status === 0) return true;
  if (result.status === 1) return false;
  const detail = result.stderr.trim();
  fail(`Unable to validate commit ancestry${detail ? `: ${detail}` : '.'}`);
}

function validateTagChronology(tags) {
  for (let index = 1; index < tags.length; index += 1) {
    const previous = tags[index - 1];
    const current = tags[index];
    if (!isStrictAncestor(previous.commit, current.commit)) {
      if (HISTORICAL_DIVERGED_RELEASE_PAIRS.has(`${previous.tag}..${current.tag}`)) continue;
      fail(
        `Release tags must be ordered from oldest to newest with each tag a strict ancestor ` +
          `of the next: ${previous.tag} must precede ${current.tag}.`,
      );
    }
  }
}

function writeChangelog(edition, content) {
  const target = changelogPath(edition);
  const temporaryPath = path.join(
    path.dirname(target),
    `.${path.basename(target)}.${process.pid}.${Date.now()}.${Math.random()
      .toString(16)
      .slice(2)}.tmp`,
  );
  try {
    fs.writeFileSync(temporaryPath, content, 'utf8');
    fs.renameSync(temporaryPath, target);
  } catch (error) {
    try {
      fs.rmSync(temporaryPath, { force: true });
    } catch {
      // Preserve the original error while best-effort cleaning the temporary file.
    }
    fail(
      `Unable to write ${path.relative(REPOSITORY_ROOT, target)} atomically: ${error instanceof Error ? error.message : String(error)}`,
    );
  }
}

function generate(edition, versionArg, previousTag) {
  if (!versionArg || previousTag === undefined) {
    fail(
      'Usage: node scripts/changelog.mjs generate <tauri|swift> <X.Y.Z|X.Y.Z-beta.N> <previous-published-tag|none>',
    );
  }
  const version = normalizeVersion(versionArg);
  if (edition === 'swift' && previousTag === 'none') {
    if (version !== '0.0.1')
      fail('Only the first Swift release (0.0.1) may use manual release notes.');
    const changelog = readChangelog(edition);
    const versionHeading = `## v${version}`;
    let section;
    if (changelog.split('\n').some((line) => line.trim() === versionHeading)) {
      section = getReleaseSection(changelog, version);
    } else {
      const unreleasedHeading = /^## Unreleased[\t ]*$/m.exec(changelog);
      if (!unreleasedHeading || unreleasedHeading.index === undefined) {
        fail(
          'native/CHANGELOG.md must contain the manually summarized Unreleased section for v0.0.1.',
        );
      }
      const start = unreleasedHeading.index;
      const bodyStart = start + unreleasedHeading[0].length;
      const nextHeadingOffset = changelog.slice(bodyStart).search(/^##\s+/m);
      const end = nextHeadingOffset === -1 ? changelog.length : bodyStart + nextHeadingOffset;
      const body = changelog.slice(bodyStart, end);
      const notes = stripHtmlComments(body).trim();
      if (!notes)
        fail('native/CHANGELOG.md must contain the manually summarized v0.0.1 release notes.');
      const updated = `${changelog.slice(0, start)}${versionHeading}${body}${changelog.slice(end)}`;
      writeChangelog(edition, updated);
      section = `${versionHeading}${body}`;
    }
    const sanitizedSection = stripHtmlComments(section);
    const notes = sanitizedSection.replace(/^## v[^\n]+\s*/, '').trim();
    if (!notes)
      fail('native/CHANGELOG.md must contain the manually summarized v0.0.1 release notes.');
    process.stdout.write(sanitizedSection);
    return;
  }
  if (!previousTag || previousTag === 'none') {
    fail(`No published ${edition} base release was found; cannot generate a changelog range.`);
  }
  const previousCommit = resolveCommit(previousTag);
  const headCommit = resolveCommit('HEAD');
  if (previousCommit === headCommit) {
    fail(`Cannot generate ${version}: ${previousTag} points to HEAD and has no new commits.`);
  }
  if (!isStrictAncestor(previousCommit, headCommit)) {
    fail(`Cannot generate ${version}: ${previousTag} is not an ancestor of HEAD.`);
  }
  const changelog = readChangelog(edition);
  if (new RegExp(`^## v${version.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}$`, 'm').test(changelog)) {
    fail(
      `${path.relative(REPOSITORY_ROOT, changelogPath(edition))} already contains version ${version}.`,
    );
  }
  const release = renderSection(version, `${previousTag}..HEAD`, edition);
  const existingEntries = changelog.replace(/^# Changelog\s*/m, '').trimStart();
  const updated = `# Changelog\n\n${release}\n${existingEntries}`;
  writeChangelog(edition, updated);
  process.stdout.write(release);
}

function amend(edition, versionArg, prepareMergeSha, retrySha) {
  if (!versionArg || !prepareMergeSha || !retrySha) {
    fail(
      'Usage: node scripts/changelog.mjs amend <tauri|swift> <X.Y.Z|X.Y.Z-beta.N> <prepare-merge-sha> <retry-sha>',
    );
  }
  const version = normalizeVersion(versionArg);
  for (const [name, sha] of [
    ['prepare-release merge', prepareMergeSha],
    ['retry source', retrySha],
  ]) {
    if (!/^[0-9a-f]{40}$/.test(sha)) {
      fail(`${name} must be a full 40-character commit SHA.`);
    }
  }

  const baseCommit = resolveCommit(prepareMergeSha);
  const headCommit = resolveCommit(retrySha);
  if (baseCommit !== prepareMergeSha || headCommit !== retrySha) {
    fail('Resolved changelog range does not match the supplied commit SHAs.');
  }
  if (baseCommit !== headCommit && !isStrictAncestor(baseCommit, headCommit)) {
    fail(`Prepare-release merge ${baseCommit} is not an ancestor of retry source ${headCommit}.`);
  }

  const changelog = readChangelog(edition);
  const heading = `## v${version}`;
  const headingCount = changelog.split('\n').filter((line) => line.trim() === heading).length;
  if (headingCount !== 1) {
    fail(
      `${path.relative(REPOSITORY_ROOT, changelogPath(edition))} must contain exactly one ${heading} section.`,
    );
  }

  const existingSection = getReleaseSection(changelog, version);
  const delta = renderSection(version, `${baseCommit}..${headCommit}`, edition, {
    excludeChangelogOnly: true,
  });
  const { addedEntries, section } = mergeReleaseSection(existingSection, delta);
  if (addedEntries === 0) {
    process.stdout.write(
      `No new ${edition} changelog entries for v${version} between ${baseCommit} and ${headCommit}.\n`,
    );
    return;
  }

  writeChangelog(edition, changelog.replace(existingSection, section));
  process.stdout.write(
    `Added ${addedEntries} ${edition} changelog entr${addedEntries === 1 ? 'y' : 'ies'} to v${version}.\n`,
  );
}

function backfill(tagArgs) {
  const replace = tagArgs[0] === '--replace';
  const releaseArgs = replace ? tagArgs.slice(1) : tagArgs;
  if (releaseArgs.length === 0) {
    fail(
      'Usage: node scripts/changelog.mjs backfill [--replace] <oldest-published-tag> [... <newest-published-tag>]',
    );
  }
  const tags = releaseArgs.map((tag) => ({ tag, version: normalizeVersion(tag) }));
  const seenTags = new Set();
  const seenVersions = new Set();
  const seenCommits = new Map();
  for (const release of tags) {
    if (seenTags.has(release.tag)) fail(`Duplicate release tag: ${release.tag}.`);
    seenTags.add(release.tag);
    if (seenVersions.has(release.version)) {
      fail(`Duplicate normalized release version: ${release.version}.`);
    }
    seenVersions.add(release.version);
    release.commit = resolveCommit(release.tag);
    const previousTag = seenCommits.get(release.commit);
    if (previousTag) {
      fail(`Release tags ${previousTag} and ${release.tag} point to the same commit.`);
    }
    seenCommits.set(release.commit, release.tag);
  }
  for (let index = 1; index < tags.length; index += 1) {
    if (compareVersions(tags[index - 1].version, tags[index].version) >= 0) {
      fail(
        `Release tags must be in strictly increasing SemVer order: ${tags[index - 1].tag} must precede ${tags[index].tag}.`,
      );
    }
  }
  validateTagChronology(tags);
  const sections = tags.map(({ tag, version }, index) => {
    const range = index === 0 ? tag : `${tags[index - 1].tag}..${tag}`;
    return renderSection(version, range, 'tauri');
  });
  const existing = readChangelog('tauri');
  if (!replace) {
    const headings = new Set(
      [
        ...existing.matchAll(
          /^## v((?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)(?:-beta\.[1-9]\d*)?)$/gm,
        ),
      ].map((match) => match[1]),
    );
    const collisions = tags
      .map(({ version }) => version)
      .filter((version) => headings.has(version));
    if (collisions.length > 0) fail(`CHANGELOG.md already contains: ${collisions.join(', ')}.`);
  }
  const header = '# Changelog\n\n';
  const content = replace
    ? `${header}${sections.reverse().join('\n')}`
    : `${header}${sections.reverse().join('\n')}${existing.replace(/^# Changelog\s*/m, '').trimStart()}`;
  writeChangelog('tauri', content);
  process.stdout.write(
    `${replace ? 'Replaced' : 'Backfilled'} ${tags.length} published releases into CHANGELOG.md.\n`,
  );
}

function printSection(command, edition, versionArg) {
  if (!versionArg) fail(`Usage: node scripts/changelog.mjs ${command} <X.Y.Z|X.Y.Z-beta.N>`);
  const version = normalizeVersion(versionArg);
  const release = getReleaseSection(readChangelog(edition), version);
  process.stdout.write(command === 'notes' ? filterUpdaterNotes(release) : release);
}

function main() {
  const [command, ...args] = process.argv.slice(2);
  if (command === 'generate') {
    const edition = args[0] === 'tauri' || args[0] === 'swift' ? args[0] : 'tauri';
    const versionIndex = edition === 'tauri' && args[0] !== 'tauri' && args[0] !== 'swift' ? 0 : 1;
    generate(edition, args[versionIndex], args[versionIndex + 1]);
  } else if (command === 'amend') {
    const edition = args[0];
    if (edition !== 'tauri' && edition !== 'swift') fail('Edition must be tauri or swift.');
    amend(edition, args[1], args[2], args[3]);
  } else if (command === 'backfill') backfill(args);
  else if (command === 'section' || command === 'notes') {
    const edition = args[0] === 'tauri' || args[0] === 'swift' ? args[0] : 'tauri';
    const version =
      edition === 'tauri' && args[0] !== 'tauri' && args[0] !== 'swift' ? args[0] : args[1];
    printSection(command, edition, version);
  } else {
    fail(
      'Usage: node scripts/changelog.mjs <generate|amend|backfill|section|notes> ...\n' +
        '  generate <tauri|swift> <X.Y.Z|X.Y.Z-beta.N> <previous-published-tag|none>\n' +
        '  amend <tauri|swift> <X.Y.Z|X.Y.Z-beta.N> <prepare-merge-sha> <retry-sha>\n' +
        '  backfill [--replace] <oldest-published-tag> [... <newest-published-tag>]\n' +
        '  section <tauri|swift> <X.Y.Z|X.Y.Z-beta.N>\n' +
        '  notes <tauri|swift> <X.Y.Z|X.Y.Z-beta.N>',
    );
  }
}

try {
  main();
} catch (error) {
  console.error(`ERROR: ${error instanceof Error ? error.message : String(error)}`);
  process.exitCode = 1;
}
