import process from 'node:process';

const CORE_NUMBER = '(?:0|[1-9]\\d*)';
const BETA_NUMBER = '(?:[1-9]\\d*)';
export const VERSION_PATTERN = new RegExp(
  `^v?${CORE_NUMBER}\\.${CORE_NUMBER}\\.${CORE_NUMBER}(?:-beta\\.${BETA_NUMBER})?$`,
);

function fail(message) {
  throw new Error(message);
}

export function parseVersion(value) {
  if (typeof value !== 'string') fail(`Invalid version "${String(value)}".`);
  const candidate = value.trim();
  if (!VERSION_PATTERN.test(candidate)) {
    fail(`Invalid version "${candidate}". Use X.Y.Z, X.Y.Z-beta.N, or the same with a v prefix.`);
  }

  const normalized = candidate.startsWith('v') ? candidate.slice(1) : candidate;
  const match = /^(\d+)\.(\d+)\.(\d+)(?:-beta\.(\d+))?$/.exec(normalized);
  if (!match) fail(`Invalid version "${candidate}".`);
  return {
    major: Number(match[1]),
    minor: Number(match[2]),
    patch: Number(match[3]),
    beta: match[4] === undefined ? null : Number(match[4]),
    normalized,
    tag: `v${normalized}`,
  };
}

export function normalizeVersion(value) {
  return parseVersion(value).normalized;
}

export function compareVersions(left, right) {
  const a = typeof left === 'string' ? parseVersion(left) : left;
  const b = typeof right === 'string' ? parseVersion(right) : right;
  for (const key of ['major', 'minor', 'patch']) {
    if (a[key] !== b[key]) return a[key] > b[key] ? 1 : -1;
  }
  if (a.beta === b.beta) return 0;
  if (a.beta === null) return 1;
  if (b.beta === null) return -1;
  return a.beta > b.beta ? 1 : -1;
}

export function isPrerelease(value) {
  return (typeof value === 'string' ? parseVersion(value) : value).beta !== null;
}

export function coreVersion(value) {
  const parsed = typeof value === 'string' ? parseVersion(value) : value;
  return `${parsed.major}.${parsed.minor}.${parsed.patch}`;
}

export function assertGreaterVersion(target, current) {
  if (compareVersions(target, current) <= 0) {
    fail(
      `Target version ${normalizeVersion(target)} must be greater than current version ${normalizeVersion(current)}.`,
    );
  }
}

export function releaseTag(edition, version) {
  if (edition !== 'tauri' && edition !== 'swift') fail(`Unknown release edition: ${edition}.`);
  return `${edition === 'swift' ? 'native-v' : 'v'}${normalizeVersion(version)}`;
}

/** Find the highest published version in each channel for one edition. */
export function latestPublishedVersions(edition, releases) {
  if (edition !== 'tauri' && edition !== 'swift') fail(`Unknown release edition: ${edition}.`);
  const prefix = edition === 'swift' ? 'native-v' : 'v';
  if (!Array.isArray(releases)) fail('GitHub releases response must be an array.');
  const latest = { stable: null, beta: null };
  for (const release of releases) {
    if (release.draft || !release.published_at || typeof release.tag_name !== 'string') continue;
    if (!release.tag_name.startsWith(prefix)) continue;
    const candidate = release.tag_name.slice(prefix.length);
    // A release tag must have exactly the edition's prefix, not another v prefix.
    if (candidate.startsWith('v') || !VERSION_PATTERN.test(candidate)) continue;
    const parsed = parseVersion(candidate);
    const channel = parsed.beta === null ? 'stable' : 'beta';
    if (latest[channel] === null || compareVersions(parsed, latest[channel]) > 0) {
      latest[channel] = parsed.normalized;
    }
  }
  return latest;
}

export function assertGreaterThanPublished(target, latest) {
  const version = normalizeVersion(target);
  for (const channel of ['stable', 'beta']) {
    const current = latest[channel];
    if (current !== null && compareVersions(version, current) <= 0) {
      fail(
        `Target version ${version} must be greater than the latest published ${channel} version ${current}.`,
      );
    }
  }
}

export function releasePrerelease(version) {
  return isPrerelease(version);
}

function releaseVersion(release, edition) {
  const prefix = edition === 'swift' ? 'native-v' : 'v';
  if (typeof release.tag_name !== 'string' || !release.tag_name.startsWith(prefix)) return null;
  try {
    return parseVersion(release.tag_name.slice(prefix.length));
  } catch {
    return null;
  }
}

function newestPublishedStable(releases, edition, target) {
  const stable = releases
    .filter((release) => !release.draft && !release.prerelease && release.published_at)
    .map((release) => ({ release, version: releaseVersion(release, edition) }))
    .filter(({ version }) => version !== null)
    .filter(({ version }) => version.beta === null)
    .filter(({ version }) => compareVersions(version, target) < 0)
    .sort((left, right) => {
      return compareVersions(right.version, left.version);
    });
  return stable[0]?.release.tag_name ?? null;
}

/** Select the published release used as the changelog range base. */
export function selectChangelogBase(version, releases, edition = 'tauri') {
  if (edition !== 'tauri' && edition !== 'swift') fail(`Unknown release edition: ${edition}.`);
  const target = typeof version === 'string' ? parseVersion(version) : version;
  const published = Array.isArray(releases) ? releases : [];
  if (target.beta !== null) {
    const sameCoreBeta = published
      .filter((release) => !release.draft && release.prerelease && release.published_at)
      .map((release) => ({ release, version: releaseVersion(release, edition) }))
      .filter(
        ({ version: candidate }) =>
          candidate && candidate.beta !== null && coreVersion(candidate) === coreVersion(target),
      )
      .filter(({ version: candidate }) => compareVersions(candidate, target) < 0)
      .sort((left, right) => compareVersions(right.version, left.version));
    if (sameCoreBeta.length > 0) return sameCoreBeta[0].release.tag_name;
  }
  return newestPublishedStable(published, edition, target);
}

async function readStdin() {
  const chunks = [];
  for await (const chunk of process.stdin) chunks.push(chunk);
  return Buffer.concat(chunks).toString('utf8');
}

if (process.argv[2] === 'normalize') {
  try {
    const version = normalizeVersion(process.argv[3] ?? '');
    process.stdout.write(
      `version=${version}\nprerelease=${releasePrerelease(version) ? 'true' : 'false'}\n`,
    );
  } catch (error) {
    console.error(`ERROR: ${error instanceof Error ? error.message : String(error)}`);
    process.exitCode = 1;
  }
} else if (process.argv[2] === 'validate') {
  try {
    const target = normalizeVersion(process.argv[3] ?? '');
    const current = normalizeVersion(process.argv[4] ?? '');
    assertGreaterVersion(target, current);
    process.stdout.write(
      `version=${target}\nprerelease=${releasePrerelease(target) ? 'true' : 'false'}\n`,
    );
  } catch (error) {
    console.error(`ERROR: ${error instanceof Error ? error.message : String(error)}`);
    process.exitCode = 1;
  }
} else if (process.argv[2] === 'base') {
  try {
    const edition =
      process.argv[3] === 'tauri' || process.argv[3] === 'swift' ? process.argv[3] : 'tauri';
    const version =
      edition === 'tauri' && process.argv[3] !== 'tauri' && process.argv[3] !== 'swift'
        ? process.argv[3]
        : process.argv[4];
    const pages = JSON.parse(await readStdin());
    const releases = Array.isArray(pages) && pages.every(Array.isArray) ? pages.flat() : pages;
    const tag = selectChangelogBase(version, releases, edition);
    process.stdout.write(`${tag ?? 'none'}\n`);
  } catch (error) {
    console.error(`ERROR: ${error instanceof Error ? error.message : String(error)}`);
    process.exitCode = 1;
  }
} else if (process.argv[2] === 'validate-published') {
  try {
    const edition = process.argv[3];
    const target = normalizeVersion(process.argv[4] ?? '');
    const pages = JSON.parse(await readStdin());
    const releases = Array.isArray(pages) && pages.every(Array.isArray) ? pages.flat() : pages;
    const latest = latestPublishedVersions(edition, releases);
    assertGreaterThanPublished(target, latest);
    process.stdout.write(
      `version=${target}\ntag=${releaseTag(edition, target)}\n` +
        `prerelease=${releasePrerelease(target) ? 'true' : 'false'}\n` +
        `latest_stable=${latest.stable ?? ''}\nlatest_beta=${latest.beta ?? ''}\n`,
    );
  } catch (error) {
    console.error(`ERROR: ${error instanceof Error ? error.message : String(error)}`);
    process.exitCode = 1;
  }
}
