import { readFile, rename, rm, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { compareVersions, isPrerelease, normalizeVersion } from './release-version.mjs';

const REPOSITORY_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const CASK_PATH = path.join(REPOSITORY_ROOT, 'Casks', 'mc-vector-native.rb');

function normalizeSha256(value) {
  const digest = typeof value === 'string' ? value.toLowerCase() : '';
  if (!/^[a-f0-9]{64}$/.test(digest)) {
    throw new Error('SHA-256 must be a 64-character hexadecimal digest.');
  }
  return digest;
}

function renderCask(version, sha256) {
  return `cask 'mc-vector-native' do
  version "${version}"
  sha256 "${sha256}"

  url "https://github.com/tukuyomil032/MC-Vector/releases/download/native-v#{version}/MC-Vector_Native_#{version}.zip"
  name 'MC-Vector Native'
  desc 'Native SwiftUI edition of the Minecraft server management app'
  homepage 'https://github.com/tukuyomil032/MC-Vector'

  livecheck do
    url 'https://github.com/tukuyomil032/MC-Vector.git'
    strategy :git do |tags|
      tags.filter_map { |tag| tag[/^native-v(\\d+\\.\\d+\\.\\d+)$/, 1] }
    end
  end

  depends_on macos: ">= :sequoia"
  auto_updates true
  app 'MC-Vector Native.app'

  caveats <<~EOS
    MC-Vector Native is ad-hoc signed and not notarized by Apple.
    macOS blocks the app the first time you open it. To allow it:
      open System Settings > Privacy & Security, scroll down, and click Open Anyway.
    The Native and Tauri editions share application data. Uninstalling this Cask keeps that data.
  EOS
end
`;
}

export function updateNativeCaskSource(source, versionArg, sha256Arg) {
  const version = normalizeVersion(versionArg);
  if (isPrerelease(version)) {
    throw new Error(`The Homebrew Cask only tracks stable releases; received ${version}.`);
  }
  const sha256 = normalizeSha256(sha256Arg);
  if (!source) {
    return { source: renderCask(version, sha256), changed: true, reason: 'created', version };
  }

  const currentVersionMatch = /^\s*version\s+"([^"]+)"\s*$/m.exec(source);
  const currentSha256Match = /^\s*sha256\s+"([a-fA-F0-9]{64})"\s*$/m.exec(source);
  if (!currentVersionMatch || !currentSha256Match) {
    throw new Error('The Native Homebrew Cask is missing a valid version or SHA-256.');
  }
  const currentVersion = normalizeVersion(currentVersionMatch[1]);
  if (compareVersions(version, currentVersion) < 0) {
    return { source, changed: false, reason: 'older_version', currentVersion, version };
  }
  const updatedSource = source
    .replace(/^([\t ]*version[\t ]+)"[^"]+"([\t ]*)$/m, `$1"${version}"$2`)
    .replace(/^([\t ]*sha256[\t ]+)"[a-fA-F0-9]{64}"([\t ]*)$/m, `$1"${sha256}"$2`);
  return {
    source: updatedSource,
    changed: updatedSource !== source,
    reason: updatedSource === source ? 'unchanged' : 'updated',
    currentVersion,
    version,
  };
}

async function readExistingCask() {
  try {
    return await readFile(CASK_PATH, 'utf8');
  } catch (error) {
    if (error?.code === 'ENOENT') return '';
    throw error;
  }
}

async function main() {
  const [versionArg, sha256Arg] = process.argv.slice(2);
  if (!versionArg || !sha256Arg) {
    throw new Error(
      'Usage: node scripts/update-homebrew-native-cask.mjs <stable-version> <sha256>',
    );
  }
  const result = updateNativeCaskSource(await readExistingCask(), versionArg, sha256Arg);
  if (result.reason === 'older_version' || result.reason === 'unchanged') {
    process.stdout.write(`Native Homebrew Cask ${result.reason}: ${result.version}.\n`);
    return;
  }
  const temporaryPath = `${CASK_PATH}.${process.pid}.tmp`;
  try {
    await writeFile(temporaryPath, result.source, 'utf8');
    await rename(temporaryPath, CASK_PATH);
  } catch (error) {
    await rm(temporaryPath, { force: true });
    throw error;
  }
  process.stdout.write(`Native Homebrew Cask ${result.reason} at ${result.version}.\n`);
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main().catch((error) => {
    console.error(`ERROR: ${error instanceof Error ? error.message : String(error)}`);
    process.exitCode = 1;
  });
}
