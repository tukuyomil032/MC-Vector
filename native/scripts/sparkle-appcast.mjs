// SPDX-License-Identifier: GPL-3.0-or-later
// Builds the Native Sparkle appcast from a signed release archive.
import { createPublicKey, verify as verifySignature } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const APPCAST_URL = 'https://tukuyomil032.github.io/MC-Vector/appcast.xml';
const REPOSITORY_URL = 'https://github.com/tukuyomil032/MC-Vector';

function fail(message) {
  throw new Error(message);
}

function escapeRegExp(value) {
  return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function assertXmlText(value, label) {
  for (const character of value) {
    const codePoint = character.codePointAt(0);
    const isValid =
      codePoint === 0x9 ||
      codePoint === 0xa ||
      codePoint === 0xd ||
      (codePoint >= 0x20 && codePoint <= 0xd7ff) ||
      (codePoint >= 0xe000 && codePoint <= 0xfffd) ||
      (codePoint >= 0x10000 && codePoint <= 0x10ffff);
    if (!isValid) fail(`${label} contains a character that XML 1.0 does not allow.`);
  }
}

function escapeXml(value, label = 'XML text') {
  assertXmlText(value, label);
  return value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');
}

function decodeXml(value) {
  return value
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&amp;', '&');
}

function readAttribute(tag, name, label) {
  const match = new RegExp(`(?:^|\\s)${escapeRegExp(name)}\\s*=\\s*"([^"]*)"`).exec(tag);
  if (!match) fail(`${label} is missing the ${name} attribute.`);
  return decodeXml(match[1]);
}

function parseVersion(version) {
  const match =
    /^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-((?:0|[1-9]\d*|\d*[A-Za-z-][0-9A-Za-z-]*)(?:\.(?:0|[1-9]\d*|\d*[A-Za-z-][0-9A-Za-z-]*))*))?$/.exec(
      version,
    );
  if (!match) fail(`Invalid release version: ${version}`);
  return {
    core: match.slice(1, 4).map(Number),
    prerelease: match[4]?.split('.') ?? [],
  };
}

export function compareVersions(left, right) {
  const a = parseVersion(left);
  const b = parseVersion(right);
  for (let index = 0; index < a.core.length; index += 1) {
    if (a.core[index] !== b.core[index]) return a.core[index] < b.core[index] ? -1 : 1;
  }
  if (a.prerelease.length === 0 || b.prerelease.length === 0) {
    if (a.prerelease.length === b.prerelease.length) return 0;
    return a.prerelease.length === 0 ? 1 : -1;
  }
  const count = Math.min(a.prerelease.length, b.prerelease.length);
  for (let index = 0; index < count; index += 1) {
    const leftPart = a.prerelease[index];
    const rightPart = b.prerelease[index];
    if (leftPart === rightPart) continue;
    const leftNumeric = /^(0|[1-9]\d*)$/.test(leftPart);
    const rightNumeric = /^(0|[1-9]\d*)$/.test(rightPart);
    if (leftNumeric && rightNumeric) {
      const leftNumber = BigInt(leftPart);
      const rightNumber = BigInt(rightPart);
      return leftNumber < rightNumber ? -1 : 1;
    }
    if (leftNumeric !== rightNumeric) return leftNumeric ? -1 : 1;
    return leftPart < rightPart ? -1 : 1;
  }
  if (a.prerelease.length === b.prerelease.length) return 0;
  return a.prerelease.length < b.prerelease.length ? -1 : 1;
}

function parseExistingItems(xml) {
  if (!xml.trim()) return [];
  if (!/<rss\b/i.test(xml)) fail('Existing appcast is not an RSS document.');
  const channel = /<channel(?:\s[^>]*)?>([\s\S]*?)<\/channel>/i.exec(xml);
  if (!channel) fail('Existing appcast has no channel element.');

  const itemPattern = /<item(?:\s[^>]*)?>[\s\S]*?<\/item>/gi;
  const items = [...channel[1].matchAll(itemPattern)].map((match) => match[0]);
  const openingItems = channel[1].match(/<item(?:\s[^>]*)?>/gi) ?? [];
  if (openingItems.length !== items.length)
    fail('Existing appcast has an incomplete item element.');

  return items.map((item) => {
    const enclosure = /<enclosure\b[^>]*\/?\s*>/i.exec(item)?.[0];
    if (!enclosure) fail('Existing appcast item has no enclosure.');
    const version = readAttribute(enclosure, 'sparkle:version', 'Existing appcast enclosure');
    const shortVersion = readAttribute(
      enclosure,
      'sparkle:shortVersionString',
      'Existing appcast enclosure',
    );
    const channelMatch = /<sparkle:channel>([^<]+)<\/sparkle:channel>/i.exec(item);
    const updateChannel = channelMatch ? decodeXml(channelMatch[1]) : 'stable';
    if (updateChannel !== 'stable' && updateChannel !== 'beta') {
      fail(`Existing appcast item has an unsupported channel: ${updateChannel}`);
    }
    parseVersion(shortVersion);
    if (!/^(0|[1-9]\d*)$/.test(version) || !Number.isSafeInteger(Number(version))) {
      fail(`Existing appcast item has an invalid bundle version: ${version}`);
    }
    return { item, version: Number(version), shortVersion, channel: updateChannel };
  });
}

export function parseSignatureOutput(output) {
  const match = /^\s*sparkle:edSignature="([A-Za-z0-9+/]+={0,2})"\s+length="(0|[1-9]\d*)"\s*$/.exec(
    output,
  );
  if (!match) fail('Sparkle sign_update did not return a valid signature and archive length.');
  const signature = match[1];
  const signatureBytes = Buffer.from(signature, 'base64');
  if (signatureBytes.length !== 64 || signatureBytes.toString('base64') !== signature) {
    fail('Sparkle sign_update returned an invalid EdDSA signature.');
  }
  const length = Number(match[2]);
  if (!Number.isSafeInteger(length) || length < 1)
    fail('Sparkle sign_update returned an invalid archive length.');
  return { signature, length };
}

export function validatePublicKey(value) {
  const publicKey = String(value ?? '').trim();
  const bytes = Buffer.from(publicKey, 'base64');
  if (
    !/^[A-Za-z0-9+/]{43}=$/.test(publicKey) ||
    bytes.length !== 32 ||
    bytes.toString('base64') !== publicKey
  ) {
    fail(
      'Sparkle public key is missing or invalid. Configure native/Resources/sparkle-public-key.txt with the base64 SUPublicEDKey matching SPARKLE_ED_PRIVATE_KEY.',
    );
  }
  return publicKey;
}

export function verifyArchiveSignature({ publicKey, archiveBytes, signatureOutput }) {
  const parsedPublicKey = validatePublicKey(publicKey);
  const { signature } = parseSignatureOutput(signatureOutput);
  const spkiPrefix = Buffer.from('302a300506032b6570032100', 'hex');
  const key = createPublicKey({
    key: Buffer.concat([spkiPrefix, Buffer.from(parsedPublicKey, 'base64')]),
    format: 'der',
    type: 'spki',
  });
  if (!verifySignature(null, archiveBytes, key, Buffer.from(signature, 'base64'))) {
    fail(
      'Sparkle signature does not match native/Resources/sparkle-public-key.txt. Configure it with the public key matching SPARKLE_ED_PRIVATE_KEY.',
    );
  }
  return true;
}

function validateReleaseItem({
  version,
  bundleVersion,
  channel,
  url,
  signature,
  length,
  pubDate,
  releaseNotes,
}) {
  const parsedVersion = parseVersion(version);
  if (
    !/^(0|[1-9]\d*)$/.test(String(bundleVersion)) ||
    !Number.isSafeInteger(Number(bundleVersion)) ||
    Number(bundleVersion) < 1
  ) {
    fail(`Invalid CFBundleVersion: ${bundleVersion}`);
  }
  if (channel !== 'stable' && channel !== 'beta') fail(`Invalid release channel: ${channel}`);
  if (parsedVersion.prerelease.length > 0 !== (channel === 'beta')) {
    fail(`Release version ${version} does not match the ${channel} channel.`);
  }
  let parsedUrl;
  try {
    parsedUrl = new URL(url);
  } catch {
    fail('Release archive URL is invalid.');
  }
  if (parsedUrl.protocol !== 'https:' || parsedUrl.username || parsedUrl.password) {
    fail('Release archive URL must be HTTPS and contain no credentials.');
  }
  const parsedSignature = parseSignatureOutput(
    `sparkle:edSignature="${signature}" length="${length}"`,
  );
  const parsedDate = new Date(pubDate);
  if (!Number.isFinite(parsedDate.getTime())) fail(`Invalid appcast publication date: ${pubDate}`);
  const notes = String(releaseNotes ?? '').trim();
  if (!notes) fail('Release notes must not be empty.');
  return {
    version,
    bundleVersion: String(bundleVersion),
    channel,
    url: parsedUrl.toString(),
    signature: parsedSignature.signature,
    length: parsedSignature.length,
    pubDate: parsedDate.toUTCString(),
    releaseNotes: notes,
  };
}

function makeItem(release) {
  const channel = release.channel === 'beta' ? '  <sparkle:channel>beta</sparkle:channel>\n' : '';
  const escapedVersion = escapeXml(release.version, 'Version');
  const escapedUrl = escapeXml(release.url, 'Release URL');
  const escapedSignature = escapeXml(release.signature, 'Sparkle signature');
  return [
    '  <item>',
    `    <title>MC-Vector Native ${escapedVersion}</title>`,
    `    <link>${escapedUrl}</link>`,
    `    <description sparkle:format="markdown">${escapeXml(release.releaseNotes, 'Release notes')}</description>`,
    `    <pubDate>${escapeXml(release.pubDate, 'Publication date')}</pubDate>`,
    `    <enclosure url="${escapedUrl}" sparkle:version="${release.bundleVersion}" sparkle:shortVersionString="${escapedVersion}" length="${release.length}" type="application/octet-stream" sparkle:edSignature="${escapedSignature}" />`,
    channel.trimEnd(),
    '  </item>',
  ]
    .filter(Boolean)
    .join('\n');
}

export function createAppcast({
  existingFeed = '',
  version,
  bundleVersion,
  channel,
  url,
  signature,
  length,
  pubDate,
  releaseNotes,
}) {
  const release = validateReleaseItem({
    version,
    bundleVersion,
    channel,
    url,
    signature,
    length,
    pubDate,
    releaseNotes,
  });
  const existingItems = parseExistingItems(existingFeed);
  const buildVersion = Number(release.bundleVersion);
  if (existingItems.some((entry) => entry.version >= buildVersion)) {
    fail(
      `CFBundleVersion ${release.bundleVersion} must be greater than every existing Native appcast item.`,
    );
  }
  const sameChannelItems = existingItems.filter((entry) => entry.channel === release.channel);
  if (sameChannelItems.some((entry) => compareVersions(release.version, entry.shortVersion) <= 0)) {
    fail(
      `${release.channel} version ${release.version} must be newer than every existing ${release.channel} appcast item.`,
    );
  }

  const items = [
    makeItem(release),
    ...existingItems.sort((left, right) => right.version - left.version).map((entry) => entry.item),
  ];
  return [
    '<?xml version="1.0" encoding="UTF-8"?>',
    '<rss version="2.0" xmlns:atom="http://www.w3.org/2005/Atom" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">',
    ' <channel>',
    '  <title>MC-Vector Native</title>',
    `  <link>${REPOSITORY_URL}</link>`,
    '  <description>MC-Vector Native updates</description>',
    '  <language>en</language>',
    `  <atom:link href="${APPCAST_URL}" rel="self" type="application/rss+xml" />`,
    ...items,
    ' </channel>',
    '</rss>',
    '',
  ].join('\n');
}

function runCli() {
  const [command, ...args] = process.argv.slice(2);
  if (command === 'parse-signature' && args.length === 1) {
    const result = parseSignatureOutput(args[0]);
    process.stdout.write(`signature=${result.signature}\nlength=${result.length}\n`);
    return;
  }
  if (command === 'validate-public-key' && args.length === 0) {
    validatePublicKey(readFileSync(0, 'utf8'));
    process.stdout.write('Sparkle public key is a valid 32-byte Ed25519 key.\n');
    return;
  }
  if (command === 'verify-signature' && args.length === 2) {
    const [version, signatureOutput] = args;
    parseVersion(version);
    const archivePath = `native/.build/release/MC-Vector_Native_${version}.zip`;
    verifyArchiveSignature({
      publicKey: readFileSync(0, 'utf8'),
      archiveBytes: readFileSync(archivePath),
      signatureOutput,
    });
    process.stdout.write('Sparkle archive signature matches the configured public key.\n');
    return;
  }
  if (command === 'append' && args.length === 7) {
    const [version, bundleVersion, channel, url, signature, length, pubDate] = args;
    const existingPath = 'gh-pages-deploy/appcast.xml';
    let existingFeed = '';
    try {
      existingFeed = readFileSync(existingPath, 'utf8');
    } catch (error) {
      if (error.code !== 'ENOENT') throw error;
    }
    const releaseNotes = readFileSync(0, 'utf8');
    process.stdout.write(
      createAppcast({
        existingFeed,
        version,
        bundleVersion,
        channel,
        url,
        signature,
        length,
        pubDate,
        releaseNotes,
      }),
    );
    return;
  }
  fail(
    'Usage: sparkle-appcast.mjs parse-signature <sign_update-output> | validate-public-key | verify-signature <version> <sign_update-output> | append <version> <bundle-version> <stable|beta> <url> <signature> <length> <date>',
  );
}

if (process.argv[1] && fileURLToPath(import.meta.url) === resolve(process.argv[1])) {
  try {
    runCli();
  } catch (error) {
    process.stderr.write(`${error.message}\n`);
    process.exitCode = 1;
  }
}
