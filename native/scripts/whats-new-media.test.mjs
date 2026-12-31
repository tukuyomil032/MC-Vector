// SPDX-License-Identifier: GPL-3.0-or-later
import assert from 'node:assert/strict';
import test from 'node:test';
import { checkRelease, clipUrl, withMedia, wordProblems } from './whats-new-media.mjs';

const words = (name) => ({ title: `${name} title`, text: `${name} text` });
const draft = () => ({
  releases: [
    { version: '0.0.1', features: [{ id: 'old', en: words('old'), ja: words('古い') }] },
    { version: '0.0.2', features: [{ id: 'files', en: words('files'), ja: words('ファイル') }] },
  ],
});
const read = (name) => Buffer.from(`film ${name}`);
const published = async (url) => read(url.split('/').at(-1));

test('fills in the recordings of one version and leaves the others alone', () => {
  const filled = withMedia(draft(), '0.0.2', read);
  assert.deepEqual(filled.releases[0], draft().releases[0]);
  const { ja } = filled.releases[1].features[0];
  assert.equal(ja.title, 'ファイル title');
  assert.equal(ja.video.url, clipUrl('0.0.2', 'files', 'ja'));
  assert.equal(ja.video.size, read('files-ja.mp4').length);
  assert.match(ja.video.sha256, /^[0-9a-f]{64}$/);
});

test('the recordings are on GitHub Pages, in a folder of their version', () => {
  assert.equal(
    clipUrl('1.0.0', 'files', 'ja'),
    'https://tukuyomil032.github.io/MC-Vector/whats-new/1.0.0/files-ja.mp4',
  );
});

test('a complete stable version passes', async () => {
  assert.equal(
    await checkRelease(withMedia(draft(), '0.0.2', read), '0.0.2', published),
    'complete',
  );
});

test('a beta needs nothing', async () => {
  assert.equal(await checkRelease({ releases: [] }, '0.0.2-beta.6', published), 'beta');
});

test('a stable version without features is stopped', async () => {
  await assert.rejects(
    checkRelease({ releases: [] }, '0.0.2', published),
    /no features for 0\.0\.2/,
  );
  const empty = { releases: [{ version: '0.0.2', features: [] }] };
  await assert.rejects(checkRelease(empty, '0.0.2', published), /no features/);
});

test('a missing language is stopped', async () => {
  const content = withMedia(draft(), '0.0.2', read);
  delete content.releases[1].features[0].ja;
  await assert.rejects(checkRelease(content, '0.0.2', published), /files has no ja title/);
});

test('a recording that is not published, or another one, is stopped', async () => {
  const content = withMedia(draft(), '0.0.2', read);
  const missing = async () => {
    throw new Error('answered 404');
  };
  await assert.rejects(checkRelease(content, '0.0.2', missing), /answered 404/);
  const other = async () => Buffer.from('another film');
  await assert.rejects(checkRelease(content, '0.0.2', other), /not the one in whats-new\.json/);
});

test('words without recordings are stopped', async () => {
  await assert.rejects(checkRelease(draft(), '0.0.2', published), /files-en\.mp4 must be at/);
});

test('ids are file names and are used once', () => {
  const feature = { id: 'Files!', en: words('a'), ja: words('b') };
  assert.equal(wordProblems({ features: [feature, feature] }).length, 3);
});
