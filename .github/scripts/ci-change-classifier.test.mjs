import assert from 'node:assert/strict';
import test from 'node:test';

import { shouldRunMacOS } from './ci-change-classifier.mjs';

test('skips macOS checks for docs-only changes when release is disabled', () => {
  assert.equal(shouldRunMacOS({
    eventName: 'push',
    releaseEnabled: false,
    comparison: { available: true, changedPaths: ['README.md', 'docs/README.zh-CN.md'] },
  }), false);
});

test('runs macOS checks for Swift changes or when release is enabled', () => {
  assert.equal(shouldRunMacOS({
    eventName: 'push',
    releaseEnabled: false,
    comparison: { available: true, changedPaths: ['App/AppDelegate.swift'] },
  }), true);
  assert.equal(shouldRunMacOS({
    eventName: 'push',
    releaseEnabled: true,
    comparison: { available: true, changedPaths: ['README.md'] },
  }), true);
});
