import assert from 'node:assert/strict';
import test from 'node:test';

import { compareVersions, createReleasePlan, parseManifest, parseVersion } from './release-manifest.mjs';

test('parses stable, beta, and alpha versions', () => {
  assert.equal(parseVersion('1.2.3').channel, 'stable');
  assert.equal(parseVersion('0.1.0-beta.1').channel, 'beta');
  assert.equal(parseVersion('0.1.0-alpha.2').prerelease, true);
});

test('compares prerelease and stable versions properly', () => {
  assert.equal(compareVersions('0.1.0-alpha.1', '0.1.0-beta.1'), -1);
  assert.equal(compareVersions('0.1.0-beta.1', '0.1.0'), -1);
  assert.equal(compareVersions('0.2.0', '0.1.9'), 1);
});

test('rejects invalid manifest shape', () => {
  assert.throws(() => parseManifest('{"version":"0.1.0"}'));
  assert.throws(() => parseManifest('{"version":"0.1.0","release":"yes"}'));
});

test('plans release when enabled with valid changelog', () => {
  const plan = createReleasePlan({
    manifestSource: '{"version":"0.1.0-beta.1","release":true}',
    changelogSource: '# Changelog\n\n## [0.1.0-beta.1] - 2026-12-27\n\n### Added\n- Initial release\n',
    publishedTags: [],
  });
  assert.equal(plan.release, true);
});
