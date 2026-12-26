import assert from 'node:assert/strict';
import test from 'node:test';

import { renderXcodeVersionConfiguration } from './sync-version.mjs';

test('renders Version.xcconfig from manifest', () => {
  const output = renderXcodeVersionConfiguration('{"version":"0.1.0-beta.1","release":false}');
  assert.match(output, /MARKETING_VERSION = 0\.1\.0/);
  assert.match(output, /SESAME_UPDATE_CHANNEL = beta/);
});
