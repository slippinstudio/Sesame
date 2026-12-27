import assert from 'node:assert/strict';
import test from 'node:test';

import { shouldRunMacOS } from './ci-change-classifier.mjs';

test('skips macOS checks for docs-only changes even when release is enabled', () => {
  assert.equal(shouldRunMacOS({
    eventName: 'push',
    releaseEnabled: false,
    comparison: { available: true, changedPaths: ['README.md', 'docs/README.zh-CN.md'] },
  }), false);
  assert.equal(shouldRunMacOS({
    eventName: 'push',
    releaseEnabled: true,
    comparison: { available: true, changedPaths: ['README.md', 'LICENSE'] },
  }), false);
});

test('runs macOS checks for Swift, manifest, or manual workflow_dispatch runs', () => {
  assert.equal(shouldRunMacOS({
    eventName: 'push',
    releaseEnabled: false,
    comparison: { available: true, changedPaths: ['App/AppDelegate.swift'] },
  }), true);
  assert.equal(shouldRunMacOS({
    eventName: 'push',
    releaseEnabled: true,
    comparison: { available: true, changedPaths: ['Config/Release/manifest.json'] },
  }), true);
  assert.equal(shouldRunMacOS({
    eventName: 'workflow_dispatch',
    releaseEnabled: false,
    comparison: { available: true, changedPaths: ['README.md'] },
  }), true);
});
