import { readFileSync } from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
// @ts-ignore The release helper is JavaScript and is exercised directly by Vitest.
import * as nativeCask from '../../scripts/update-homebrew-native-cask.mjs';

const { updateNativeCaskSource } = nativeCask;

// Git checks the Cask out with CRLF on Windows.
const CASK = readFileSync(path.resolve('Casks/mc-vector-native.rb'), 'utf8').replaceAll(
  '\r\n',
  '\n',
);
const DIGEST = 'a'.repeat(64);

describe('updateNativeCaskSource', () => {
  it('creates the same Cask as the committed one', () => {
    const version = /version "([^"]+)"/.exec(CASK)?.[1];
    const digest = /sha256 "([^"]+)"/.exec(CASK)?.[1];
    expect(updateNativeCaskSource('', version, digest).source).toBe(CASK);
  });

  it('tells how to open the app for the first time', () => {
    const { source } = updateNativeCaskSource('', '1.0.0', DIGEST);
    expect(source).toContain('System Settings > Privacy & Security');
    expect(source).not.toContain('right-click');
  });

  it('changes only the version and the digest of an existing Cask', () => {
    const result = updateNativeCaskSource(CASK, '99.0.0', DIGEST);
    expect(result.reason).toBe('updated');
    expect(
      result.source
        .replace('99.0.0', /version "([^"]+)"/.exec(CASK)?.[1] ?? '')
        .replace(DIGEST, /sha256 "([^"]+)"/.exec(CASK)?.[1] ?? ''),
    ).toBe(CASK);
  });

  it('refuses a prerelease', () => {
    expect(() => updateNativeCaskSource(CASK, '99.0.0-beta.1', DIGEST)).toThrow('stable releases');
  });
});
