import assert from 'node:assert/strict';
import test from 'node:test';

import { renderCask, updateAppcastDisplayVersion, validateCaskAdvance } from './distribution-metadata.mjs';

const SHA = 'a'.repeat(64);

test('renders universal Sonoma+ Homebrew Cask with conflicts and caveats', () => {
  const betaCask = renderCask('0.1.0-beta.1', SHA);
  assert.match(betaCask, /cask "sesame@beta"/);
  assert.match(betaCask, /depends_on macos: :sonoma/);
  assert.doesNotMatch(betaCask, /desc ".*\bmacOS\b.*"/);
  assert.match(
    betaCask,
    /conflicts_with cask: \[\n    "sesame",\n    "sesame@alpha",\n  \]/,
  );
  assert.match(betaCask, /caveats <<~EOS/);
  assert.doesNotMatch(betaCask, /depends_on arch:/);

  const stableCask = renderCask('0.1.0', SHA);
  assert.match(
    stableCask,
    /conflicts_with cask: \[\n    "sesame@alpha",\n    "sesame@beta",\n  \]/,
  );
});

test('prevents cask downgrade', () => {
  assert.throws(() => validateCaskAdvance('  version "0.2.0"\n', '0.1.0'));
});

test('updates appcast shortVersionString for matching signed DMG item', () => {
  const xml = '<rss><channel><item><enclosure url="https://x/Sesame.0.1.0-beta.1.dmg" sparkle:edSignature="SIG123"/><sparkle:shortVersionString>0.1.0</sparkle:shortVersionString></item></channel></rss>';
  const updated = updateAppcastDisplayVersion(xml, '0.1.0-beta.1', 'Sesame.0.1.0-beta.1.dmg');
  assert.match(updated, /<sparkle:shortVersionString>0\.1\.0-beta\.1<\/sparkle:shortVersionString>/);
});

test('rejects unsigned appcast item even when another item is signed', () => {
  const xml = [
    '<rss><channel>',
    '<item><enclosure url="https://x/Sesame.0.1.0-beta.1.dmg" sparkle:edSignature="OLD"/><sparkle:shortVersionString>0.1.0-beta.1</sparkle:shortVersionString></item>',
    '<item><enclosure url="https://x/Sesame.0.1.0-beta.2.dmg"/><sparkle:shortVersionString>0.1.0</sparkle:shortVersionString></item>',
    '</channel></rss>',
  ].join('');
  assert.throws(() => updateAppcastDisplayVersion(xml, '0.1.0-beta.2', 'Sesame.0.1.0-beta.2.dmg'));
});
