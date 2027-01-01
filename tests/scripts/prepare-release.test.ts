import fs from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
// @ts-ignore The release helper is JavaScript and is exercised directly by Vitest.
import * as prepareRelease from '../../scripts/prepare-release.mjs';

type Files = Map<string, { text: string }>;
const computeUpdates: (files: Files, current: string, next: string) => Map<string, string> =
  prepareRelease.computeUpdates;
const getVersions: (files: Files) => string = prepareRelease.getVersions;
const TAURI_RELEASE_FILE_ORDER: string[] = prepareRelease.TAURI_RELEASE_FILE_ORDER;

const ROOT = path.resolve(import.meta.dirname, '../..');
const read = (file: string) =>
  fs.readFileSync(path.join(ROOT, file), 'utf8').replaceAll('\r\n', '\n');

describe('prepare-release for the Tauri edition', () => {
  const files: Files = new Map(
    TAURI_RELEASE_FILE_ORDER.map((file) => [file, { text: read(file) }]),
  );

  it('finds and replaces the version in every file of the repository', () => {
    const updates = computeUpdates(files, getVersions(files), '987.6.5');

    expect([...updates.keys()].sort()).toEqual([...TAURI_RELEASE_FILE_ORDER].sort());
    for (const [file, text] of updates) {
      expect(text.split('987.6.5'), file).toHaveLength(2);
    }
  });

  it('commits the same files in the workflow', () => {
    const list = /printf 'CHANGELOG\.md\\n(.+)\\n'/.exec(
      read('.github/workflows/prepare-release.yml'),
    )?.[1];

    expect(list?.split('\\n')).toEqual(TAURI_RELEASE_FILE_ORDER);
  });
});
