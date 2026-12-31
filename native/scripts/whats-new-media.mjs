// SPDX-License-Identifier: GPL-3.0-or-later
// The recordings of the new features (native/Resources/whats-new.json).
//
//   node native/scripts/whats-new-media.mjs write <version> <folder>
//     Writes the address, size and SHA-256 of <folder>/<feature id>-<en|ja>.mp4 into the file.
//   node native/scripts/whats-new-media.mjs check <version>
//     Fails unless a stable version has its features in both languages and the published
//     recordings are the ones in the file. A beta needs none.
import { createHash } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { isPrerelease, normalizeVersion } from '../../scripts/release-version.mjs';

const CONTENT = fileURLToPath(new URL('../Resources/whats-new.json', import.meta.url));
const LANGUAGES = ['en', 'ja'];
// The gh-pages branch, next to the update feeds; a release keeps the files it finds there.
const PAGES = 'https://tukuyomil032.github.io/MC-Vector';

export const mediaFolder = (version) => `whats-new/${version}`;

export const clipUrl = (version, id, language) =>
  `${PAGES}/${mediaFolder(version)}/${id}-${language}.mp4`;

export function describe(data) {
  return { size: data.length, sha256: createHash('sha256').update(data).digest('hex') };
}

function findRelease(content, version) {
  const release = content?.releases?.find((entry) => entry.version === version);
  if (!release?.features?.length) {
    throw new Error(`whats-new.json has no features for ${version}.`);
  }
  return release;
}

/** What is wrong with the words of a version; empty when they are complete. */
export function wordProblems(release) {
  const problems = [];
  const ids = new Set();
  for (const feature of release.features) {
    if (!/^[a-z0-9-]+$/.test(feature.id ?? ''))
      problems.push(`Invalid feature id "${feature.id}".`);
    if (ids.has(feature.id)) problems.push(`Feature id "${feature.id}" is used twice.`);
    ids.add(feature.id);
    for (const language of LANGUAGES) {
      for (const key of ['title', 'text']) {
        if (!feature[language]?.[key]?.trim()) {
          problems.push(`${feature.id} has no ${language} ${key}.`);
        }
      }
    }
  }
  return problems;
}

/** The content with the recordings of one version filled in. `read(name)` returns a file's bytes. */
export function withMedia(content, version, read) {
  const release = findRelease(content, version);
  const problems = wordProblems(release);
  if (problems.length > 0) throw new Error(problems.join('\n'));
  const features = release.features.map((feature) => {
    const filled = { ...feature };
    for (const language of LANGUAGES) {
      filled[language] = {
        ...feature[language],
        video: {
          url: clipUrl(version, feature.id, language),
          ...describe(read(`${feature.id}-${language}.mp4`)),
        },
      };
    }
    return filled;
  });
  return {
    ...content,
    releases: content.releases.map((entry) => (entry === release ? { ...entry, features } : entry)),
  };
}

/** Throws unless the version may be released. `download(url)` returns the published bytes. */
export async function checkRelease(content, version, download) {
  if (isPrerelease(version)) return 'beta';
  const release = findRelease(content, version);
  const problems = wordProblems(release);
  await Promise.all(
    release.features.flatMap((feature) =>
      LANGUAGES.map(async (language) => {
        const name = `${feature.id}-${language}.mp4`;
        const video = feature[language]?.video;
        const url = clipUrl(version, feature.id, language);
        if (video?.url !== url) {
          problems.push(`${name} must be at ${url}.`);
          return;
        }
        try {
          const found = describe(await download(url));
          if (found.size !== video.size || found.sha256 !== video.sha256) {
            problems.push(`${name}: the published file is not the one in whats-new.json.`);
          }
        } catch (error) {
          problems.push(`${name}: ${error instanceof Error ? error.message : String(error)}`);
        }
      }),
    ),
  );
  if (problems.length > 0) throw new Error(problems.join('\n'));
  return 'complete';
}

async function download(url) {
  const response = await fetch(url, { signal: AbortSignal.timeout(60_000) });
  if (!response.ok) throw new Error(`${url} answered ${response.status}.`);
  return Buffer.from(await response.arrayBuffer());
}

async function main([command, requested, folder]) {
  const version = normalizeVersion(requested ?? '');
  const content = JSON.parse(readFileSync(CONTENT, 'utf8'));
  if (command === 'check') {
    const result = await checkRelease(content, version, download);
    process.stdout.write(
      result === 'beta'
        ? `${version} is a beta: it shows no new features.\n`
        : `The new features of ${version} are complete.\n`,
    );
  } else if (command === 'write' && folder) {
    const filled = withMedia(content, version, (name) => readFileSync(join(folder, name)));
    writeFileSync(CONTENT, `${JSON.stringify(filled, null, 2)}\n`);
    process.stdout.write(
      `Wrote ${CONTENT}.\nPublish the files in ${mediaFolder(version)} on the gh-pages branch.\n`,
    );
  } else {
    throw new Error('Usage: whats-new-media.mjs write <version> <folder> | check <version>');
  }
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main(process.argv.slice(2)).catch((error) => {
    console.error(`ERROR: ${error instanceof Error ? error.message : String(error)}`);
    process.exitCode = 1;
  });
}
