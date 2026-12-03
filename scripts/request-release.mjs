import { spawnSync } from 'node:child_process';
import { createInterface } from 'node:readline/promises';
import process from 'node:process';
import {
  assertGreaterThanPublished,
  compareVersions,
  latestPublishedVersions,
  normalizeVersion,
  releaseTag,
} from './release-version.mjs';

const PREPARE_WORKFLOW_FILE = 'prepare-release.yml';
const RETRY_WORKFLOW_FILE = 'retry-release.yml';
const REPOSITORY_URL = 'https://github.com/tukuyomil032/MC-Vector';

function fail(message) {
  throw new Error(message);
}

function assertMainBranch() {
  const result = spawnSync('git', ['branch', '--show-current'], {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
  });

  if (result.error) {
    fail(
      `Unable to detect the current Git branch with \`git branch --show-current\`: ${result.error.message}`,
    );
  }

  if (result.status !== 0) {
    const detail = result.stderr?.trim();
    const suffix = detail ? `: ${detail}` : ` (exit code ${result.status})`;
    fail(`Unable to detect the current Git branch with \`git branch --show-current\`${suffix}.`);
  }

  const branch = result.stdout.trim();
  if (!branch) {
    fail('Unable to determine the current Git branch: HEAD is detached.');
  }

  if (branch !== 'main') {
    fail(`Release preparation must run from branch "main"; current branch is "${branch}".`);
  }
}

async function getRequestedEdition(readline) {
  while (true) {
    const answer = (await readline.question('Release edition (1: Tauri, 2: Swift): '))
      .trim()
      .toLowerCase();
    if (answer === '1' || answer === 'tauri') return 'tauri';
    if (answer === '2' || answer === 'swift') return 'swift';
    console.error('Choose 1 (Tauri) or 2 (Swift).');
  }
}

async function getRequestedVersion(readline, initialVersion) {
  let candidate = initialVersion;
  while (true) {
    if (candidate === undefined) {
      candidate = await readline.question('Release version (X.Y.Z, X.Y.Z-beta.N, or v-prefixed): ');
    }
    try {
      return normalizeVersion(candidate);
    } catch (error) {
      console.error(`ERROR: ${error instanceof Error ? error.message : String(error)}`);
      candidate = undefined;
    }
  }
}

function getMainSha() {
  const fetch = spawnSync('git', ['fetch', '--quiet', 'origin', 'main'], {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  if (fetch.error) fail(`Unable to fetch origin/main: ${fetch.error.message}`);
  if (fetch.status !== 0) {
    fail(`Unable to fetch origin/main${fetch.stderr?.trim() ? `: ${fetch.stderr.trim()}` : '.'}`);
  }
  const result = spawnSync('git', ['rev-parse', 'FETCH_HEAD'], {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  if (result.error) fail(`Unable to read fetched main SHA: ${result.error.message}`);
  if (result.status !== 0) {
    fail(
      `Unable to read fetched main SHA${result.stderr?.trim() ? `: ${result.stderr.trim()}` : '.'}`,
    );
  }
  const sha = result.stdout.trim();
  if (!/^[0-9a-f]{40}$/i.test(sha)) fail('Fetched main did not return a valid commit SHA.');
  return sha;
}

function getCurrentVersion(edition, sha) {
  const file = edition === 'swift' ? 'native/version.env' : 'package.json';
  const result = spawnSync('git', ['show', `${sha}:${file}`], {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  if (result.error) fail(`Unable to read ${file} from main: ${result.error.message}`);
  if (result.status !== 0) fail(`Unable to read ${file} from origin/main.`);
  try {
    if (edition === 'tauri') return normalizeVersion(JSON.parse(result.stdout).version);
    const match = /^MCVECTOR_APP_VERSION=(.+)$/m.exec(result.stdout);
    if (!match) fail('native/version.env on main is missing MCVECTOR_APP_VERSION.');
    return normalizeVersion(match[1].trim());
  } catch (error) {
    fail(
      `Unable to read the ${edition} version from main: ${error instanceof Error ? error.message : String(error)}`,
    );
  }
}

function remoteTagExists(tag) {
  const result = spawnSync(
    'git',
    ['ls-remote', '--tags', '--exit-code', 'origin', `refs/tags/${tag}`],
    { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] },
  );
  if (result.error) fail(`Unable to check tag ${tag}: ${result.error.message}`);
  if (result.status === 0) return result.stdout.trim().length > 0;
  if (result.status === 2 && !result.stdout.trim()) return false;
  fail(`Unable to check tag ${tag}${result.stderr?.trim() ? `: ${result.stderr.trim()}` : '.'}`);
}

function getPublishedReleases() {
  const result = spawnSync(
    'gh',
    ['api', '--paginate', '--slurp', 'repos/{owner}/{repo}/releases?per_page=100'],
    { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'], maxBuffer: 64 * 1024 * 1024 },
  );
  if (result.error) fail(`Unable to query published GitHub releases: ${result.error.message}`);
  if (result.status !== 0) {
    const detail = result.stderr?.trim();
    fail(`Unable to query published GitHub releases${detail ? `: ${detail}` : '.'}`);
  }
  let pages;
  try {
    pages = JSON.parse(result.stdout);
  } catch {
    fail('GitHub releases response is not valid JSON.');
  }
  if (!Array.isArray(pages) || pages.some((page) => !Array.isArray(page))) {
    fail('GitHub releases response must contain an array for each page.');
  }
  const releases = pages.flat();
  if (
    releases.some(
      (release) =>
        !release ||
        typeof release !== 'object' ||
        typeof release.draft !== 'boolean' ||
        typeof release.tag_name !== 'string' ||
        (!release.draft && typeof release.published_at !== 'string'),
    )
  ) {
    fail('GitHub releases response contains invalid release metadata.');
  }
  return releases;
}

function assertGhAvailable() {
  const result = spawnSync('gh', ['--version'], { stdio: 'ignore' });
  if (result.error?.code === 'ENOENT') {
    fail('GitHub CLI (gh) was not found. Install it from https://cli.github.com/ and try again.');
  }
  if (result.error) {
    fail(`Unable to run GitHub CLI (gh): ${result.error.message}`);
  }
  if (result.status !== 0) {
    fail('GitHub CLI (gh) is unavailable. Check the installation and try again.');
  }
}

function assertGhAuthenticated() {
  const result = spawnSync('gh', ['auth', 'status', '--hostname', 'github.com'], {
    stdio: 'ignore',
  });
  if (result.error) {
    fail(`Unable to check GitHub CLI authentication: ${result.error.message}`);
  }
  if (result.status !== 0) {
    fail('GitHub CLI is not authenticated. Run `gh auth login` and try again.');
  }
}

function getWorkflowUrl(workflowFile) {
  const result = spawnSync('gh', ['repo', 'view', '--json', 'url', '--jq', '.url'], {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'ignore'],
  });
  const repositoryUrl =
    result.status === 0 ? result.stdout.trim().replace(/\/$/, '') : REPOSITORY_URL;
  return `${repositoryUrl}/actions/workflows/${workflowFile}`;
}

function dispatchWorkflow(workflowFile, edition, version, sourceSha) {
  const args = [
    'workflow',
    'run',
    workflowFile,
    '--ref',
    'main',
    '--field',
    `edition=${edition}`,
    '--field',
    `version=${version}`,
  ];
  if (sourceSha) args.push('--field', `source_sha=${sourceSha}`);
  const result = spawnSync('gh', args, { stdio: 'inherit' });
  if (result.error) {
    fail(`Failed to dispatch ${workflowFile}: ${result.error.message}`);
  }
  if (result.status !== 0) {
    fail(
      `Failed to dispatch ${workflowFile} (exit code ${result.status}). ` +
        `Confirm that ${workflowFile} exists on main and that your token can run workflows.`,
    );
  }
}

async function confirmRetry(readline, edition, version, sourceSha) {
  const answer = (
    await readline.question(
      `Retry ${edition} ${releaseTag(edition, version)} from main ${sourceSha}? (y/N): `,
    )
  )
    .trim()
    .toLowerCase();
  if (answer !== 'y' && answer !== 'yes') fail('Release retry cancelled.');
}

async function main() {
  if (process.argv.length > 3) {
    fail('Usage: bun run release [X.Y.Z|X.Y.Z-beta.N|vX.Y.Z|vX.Y.Z-beta.N]');
  }
  assertMainBranch();
  const initialVersion = process.argv[2];
  if (initialVersion !== undefined) normalizeVersion(initialVersion);
  assertGhAvailable();
  assertGhAuthenticated();
  const sourceSha = getMainSha();
  const readline = createInterface({ input: process.stdin, output: process.stdout });
  let edition;
  let version;
  let latest;
  try {
    edition = await getRequestedEdition(readline);
    const releases = getPublishedReleases();
    latest = latestPublishedVersions(edition, releases);
    console.log(`Latest published stable: ${latest.stable ?? 'none'}`);
    console.log(`Latest published beta: ${latest.beta ?? 'none'}`);
    version = await getRequestedVersion(readline, initialVersion);
    const tag = releaseTag(edition, version);
    const releaseExists = releases.some((release) => release.tag_name === tag);
    const tagExists = remoteTagExists(tag);
    if (releaseExists || tagExists) {
      const state = [
        `GitHub Release: ${releaseExists ? 'exists' : 'not found'}`,
        `Git tag: ${tagExists ? 'exists' : 'not found'}`,
      ].join('; ');
      fail(`Cannot release ${tag}: ${state}. Inspect the existing release state before retrying.`);
    }

    const currentVersion = getCurrentVersion(edition, sourceSha);
    if (version === currentVersion) {
      assertGreaterThanPublished(version, latest);
      await confirmRetry(readline, edition, version, sourceSha);
      dispatchWorkflow(RETRY_WORKFLOW_FILE, edition, version, sourceSha);
      const workflowUrl = getWorkflowUrl(RETRY_WORKFLOW_FILE);
      console.log(`Release retry requested for ${edition} ${tag} from main ${sourceSha}.`);
      console.log(`Watch the workflow: ${workflowUrl}`);
      console.log(
        'If a CHANGELOG amendment PR is created, review and merge it, then run `just release` again.',
      );
      return;
    }

    if (compareVersions(version, currentVersion) < 0) {
      fail(
        `Version ${version} is older than the current ${edition} version ${currentVersion} on main.`,
      );
    }
    assertGreaterThanPublished(version, latest);
  } finally {
    readline.close();
  }
  dispatchWorkflow(PREPARE_WORKFLOW_FILE, edition, version);

  const workflowUrl = getWorkflowUrl(PREPARE_WORKFLOW_FILE);
  console.log(`Release preparation dispatched for ${edition} ${releaseTag(edition, version)}.`);
  console.log(`Watch the workflow: ${workflowUrl}`);
  console.log('Review and merge the generated PR; the Release workflow publishes after the merge.');
}

main().catch((error) => {
  console.error(`ERROR: ${error instanceof Error ? error.message : String(error)}`);
  process.exitCode = 1;
});
