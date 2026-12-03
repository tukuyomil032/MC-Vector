// SPDX-License-Identifier: GPL-3.0-or-later
import assert from 'node:assert/strict';
import { generateKeyPairSync, sign } from 'node:crypto';
import test from 'node:test';
import {
  compareVersions,
  createAppcast,
  parseSignatureOutput,
  validatePublicKey,
  verifyArchiveSignature,
} from './sparkle-appcast.mjs';

const signature = Buffer.alloc(64, 7).toString('base64');

function makeItem({ version, build, channel = 'stable' }) {
  const channelElement = channel === 'beta' ? '<sparkle:channel>beta</sparkle:channel>' : '';
  return [
    '<item>',
    `<title>MC-Vector Native ${version}</title>`,
    '<enclosure url="https://example.com/archive.zip" sparkle:version="100" sparkle:shortVersionString="1.0.0" length="1" type="application/octet-stream" sparkle:edSignature="x" />'
      .replace('sparkle:version="100"', `sparkle:version="${build}"`)
      .replace('sparkle:shortVersionString="1.0.0"', `sparkle:shortVersionString="${version}"`),
    channelElement,
    '</item>',
  ].join('');
}

function makeFeed(...items) {
  return `<rss><channel>${items.join('')}</channel></rss>`;
}

function makeAppcast(overrides = {}) {
  return createAppcast({
    existingFeed: '',
    version: '1.2.3',
    bundleVersion: '101',
    channel: 'stable',
    url: 'https://github.com/tukuyomil032/MC-Vector/releases/download/v1.2.3/MC-Vector_Native_1.2.3.zip',
    signature,
    length: '4096',
    pubDate: '2026-12-02T00:00:00Z',
    releaseNotes: 'Bug fixes',
    ...overrides,
  });
}

test('parses Sparkle signature output and preserves the archive length', () => {
  assert.deepEqual(parseSignatureOutput(`sparkle:edSignature="${signature}" length="4096"`), {
    signature,
    length: 4096,
  });
});

test('rejects malformed or non-Ed25519-sized signatures', () => {
  assert.throws(() => parseSignatureOutput('signature=secret length=4096'), /valid signature/);
  assert.throws(
    () =>
      parseSignatureOutput(
        `sparkle:edSignature="${Buffer.alloc(32).toString('base64')}" length="4096"`,
      ),
    /invalid EdDSA/,
  );
  assert.throws(
    () => parseSignatureOutput(`sparkle:edSignature="${signature}" length="0"`),
    /archive length/,
  );
});

test('requires a non-empty canonical 32-byte base64 public key', () => {
  const publicKey = Buffer.alloc(32, 9).toString('base64');
  assert.equal(validatePublicKey(`\n${publicKey}\n`), publicKey);
  assert.throws(
    () => validatePublicKey(''),
    /Configure native\/Resources\/sparkle-public-key\.txt/,
  );
  assert.throws(
    () => validatePublicKey(Buffer.alloc(31, 9).toString('base64')),
    /missing or invalid/,
  );
  assert.throws(() => validatePublicKey(`${publicKey.slice(0, -1)}A`), /missing or invalid/);
});

test('verifies the archive signature against the configured public key', () => {
  const archiveBytes = Buffer.from('signed Sparkle archive');
  const keyPair = generateKeyPairSync('ed25519');
  const publicKeyDer = keyPair.publicKey.export({ format: 'der', type: 'spki' });
  const publicKey = publicKeyDer.subarray(-32).toString('base64');
  const signatureOutput = `sparkle:edSignature="${sign(null, archiveBytes, keyPair.privateKey).toString('base64')}" length="${archiveBytes.length}"`;

  assert.equal(verifyArchiveSignature({ publicKey, archiveBytes, signatureOutput }), true);

  const differentKeyPair = generateKeyPairSync('ed25519');
  const differentPublicKey = differentKeyPair.publicKey
    .export({ format: 'der', type: 'spki' })
    .subarray(-32)
    .toString('base64');
  assert.throws(
    () => verifyArchiveSignature({ publicKey: differentPublicKey, archiveBytes, signatureOutput }),
    /does not match native\/Resources\/sparkle-public-key\.txt/,
  );
});

test('escapes appcast XML text and emits channel metadata only for beta', () => {
  const betaFeed = makeAppcast({
    version: '1.2.4-beta.1',
    bundleVersion: '102',
    channel: 'beta',
    releaseNotes: 'Fix <item> & "quotes"',
  });
  assert.match(betaFeed, /<sparkle:channel>beta<\/sparkle:channel>/);
  assert.match(betaFeed, /Fix &lt;item&gt; &amp; &quot;quotes&quot;/);

  const stableFeed = makeAppcast();
  assert.doesNotMatch(stableFeed, /<sparkle:channel>/);
});

test('preserves previous stable and beta items while putting the new item first', () => {
  const oldStable = makeItem({ version: '1.1.0', build: '90' });
  const oldBeta = makeItem({ version: '1.2.0-beta.2', build: '100', channel: 'beta' });
  const feed = makeAppcast({
    version: '1.2.0',
    bundleVersion: '101',
    existingFeed: makeFeed(oldStable, oldBeta),
  });

  assert.ok(feed.indexOf('<title>MC-Vector Native 1.2.0</title>') < feed.indexOf(oldBeta));
  assert.ok(feed.includes(oldStable));
  assert.ok(feed.includes(oldBeta));
});

test('rejects non-monotonic versions within a channel and bundle versions across channels', () => {
  const existing = makeFeed(
    makeItem({ version: '1.2.3', build: '100' }),
    makeItem({ version: '1.2.4-beta.2', build: '101', channel: 'beta' }),
  );
  assert.throws(
    () => makeAppcast({ existingFeed: existing, bundleVersion: '102' }),
    /stable version 1\.2\.3 must be newer/,
  );
  assert.throws(
    () =>
      makeAppcast({
        existingFeed: existing,
        version: '1.2.4-beta.1',
        bundleVersion: '103',
        channel: 'beta',
      }),
    /beta version 1\.2\.4-beta\.1 must be newer/,
  );
  assert.throws(
    () =>
      makeAppcast({
        existingFeed: existing,
        version: '1.2.4-beta.3',
        bundleVersion: '101',
        channel: 'beta',
      }),
    /CFBundleVersion 101 must be greater/,
  );
});

test('compares prerelease identifiers using semantic version precedence', () => {
  assert.equal(compareVersions('1.2.3-beta.9', '1.2.3-beta.10'), -1);
  assert.equal(compareVersions('1.2.3-beta.10', '1.2.3'), -1);
  assert.equal(compareVersions('1.2.4-beta.1', '1.2.3'), 1);
});

test('rejects invalid XML control characters and non-HTTPS archives', () => {
  assert.throws(() => makeAppcast({ releaseNotes: 'bad\u0001note' }), /XML 1\.0/);
  assert.throws(() => makeAppcast({ url: 'http://example.com/update.zip' }), /must be HTTPS/);
  assert.throws(
    () => makeAppcast({ version: '1.2.3-beta.1' }),
    /does not match the stable channel/,
  );
  assert.throws(() => makeAppcast({ channel: 'beta' }), /does not match the beta channel/);
});
