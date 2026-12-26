import assert from 'node:assert/strict';
import test from 'node:test';

import { renderCask, updateAppcastDisplayVersion, validateCaskAdvance } from './distribution-metadata.mjs';

const SHA = 'a'.repeat(64);

test('renders universal Sonoma+ Homebrew Cask', () => {
  const cask = renderCask('0.1.0-beta.1', SHA);
  assert.match(cask, /cask "sesame@beta"/);
  assert.match(cask, /depends_on macos: ">= :sonoma"/);
  assert.doesNotMatch(cask, /depends_on arch:/);
});

test('prevents cask downgrade', () => {
  assert.throws(() => validateCaskAdvance('  version "0.2.0"\n', '0.1.0'));
});

test('updates appcast shortVersionString for matching DMG', () => {
  const xml = '<rss><channel><item><enclosure url="https://x/Sesame.0.1.0-beta.1.dmg"/><sparkle:shortVersionString>0.1.0</sparkle:shortVersionString></item></channel></rss>';
  const updated = updateAppcastDisplayVersion(xml, '0.1.0-beta.1', 'Sesame.0.1.0-beta.1.dmg');
  assert.match(updated, /<sparkle:shortVersionString>0\.1\.0-beta\.1<\/sparkle:shortVersionString>/);
});
