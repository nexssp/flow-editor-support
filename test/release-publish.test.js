'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { publishRelease } = require('../scripts/publish-release.js');

function makeFakeGitHub({ existing = null, failCreate = 0, partialUpload = 0, failView = 0 } = {}) {
  const state = existing
    ? { exists: true, isDraft: existing.isDraft, assets: [...existing.assets] }
    : { exists: false, isDraft: false, assets: [] };
  const calls = [];
  let createFailures = failCreate;
  let partialUploads = partialUpload;
  let viewFailures = failView;

  function runCommand(args) {
    calls.push([...args]);
    const [, operation, tag] = args;
    if (operation === 'view') {
      if (viewFailures > 0) {
        viewFailures -= 1;
        throw new Error('GitHub API returned HTTP 502');
      }
      if (!state.exists) throw new Error(`release not found for ${tag} (HTTP 404)`);
      return JSON.stringify({
        isDraft: state.isDraft,
        assets: state.assets.map(name => ({ name })),
      });
    }
    if (operation === 'create') {
      if (createFailures > 0) {
        createFailures -= 1;
        throw new Error('GitHub API returned HTTP 500');
      }
      if (state.exists) throw new Error('release already exists');
      state.exists = true;
      state.isDraft = true;
      state.assets = [];
      return '';
    }
    if (operation === 'upload') {
      const repoIndex = args.indexOf('--repo');
      const files = args.slice(repoIndex + 2);
      if (partialUploads > 0) {
        partialUploads -= 1;
        if (files.length > 0 && !state.assets.includes(require('node:path').basename(files[0]))) {
          state.assets.push(require('node:path').basename(files[0]));
        }
        throw new Error('GitHub API returned HTTP 502 during asset upload');
      }
      for (const file of files) {
        const name = require('node:path').basename(file);
        if (!state.assets.includes(name)) state.assets.push(name);
      }
      return '';
    }
    if (operation === 'edit') {
      assert.ok(args.includes('--draft=false'));
      state.isDraft = false;
      return '';
    }
    throw new Error(`Unexpected gh command: ${args.join(' ')}`);
  }

  return { state, calls, runCommand };
}

test('retries transient 5xx failures and resumes a partially uploaded draft without clobbering assets', async () => {
  const github = makeFakeGitHub({ failCreate: 1, partialUpload: 1 });
  const delays = [];
  const files = [
    '/runner/dist/nexss-flow-vscode.vsix',
    '/runner/dist/nexss-flow-zed.zip',
    '/runner/dist/SHA256SUMS',
  ];
  const result = await publishRelease({
    tag: 'v0.6.7',
    repo: 'nexssp/flow-editor-support',
    files,
    runCommand: github.runCommand,
    sleepFor: async milliseconds => delays.push(milliseconds),
    log: () => {},
    maxAttempts: 4,
  });

  assert.deepEqual(delays, [1000, 2000]);
  assert.equal(result.attempts, 3);
  assert.equal(github.state.isDraft, false);
  assert.deepEqual(new Set(github.state.assets), new Set(files.map(file => require('node:path').basename(file))));
  assert.equal(github.calls.filter(args => args[1] === 'create').length, 2);
  assert.ok(github.calls.some(args => args[1] === 'edit'));
  assert.ok(github.calls.every(args => !args.includes('--clobber')));
  const uploadCalls = github.calls.filter(args => args[1] === 'upload');
  assert.equal(uploadCalls.length, 2);
  assert.equal(uploadCalls[1].length, 7, 'retry uploads only the two assets still missing');
});

test('a completed published release is an idempotent no-op', async () => {
  const files = ['/runner/dist/a.zip', '/runner/dist/b.vsix'];
  const github = makeFakeGitHub({ existing: { isDraft: false, assets: ['a.zip', 'b.vsix'] } });
  const result = await publishRelease({
    tag: 'v0.6.7',
    repo: 'nexssp/flow-editor-support',
    files,
    runCommand: github.runCommand,
    sleepFor: async () => assert.fail('a successful no-op must not sleep'),
    log: () => {},
  });
  assert.deepEqual(result, { attempts: 1, uploaded: [] });
  assert.equal(github.calls.length, 2, 'only the initial and verification release views are needed');
  assert.ok(github.calls.every(args => args[1] === 'view'));
});

test('a draft with existing assets receives only the missing assets before publishing', async () => {
  const github = makeFakeGitHub({ existing: { isDraft: true, assets: ['a.zip'] } });
  const result = await publishRelease({
    tag: 'v0.6.7',
    repo: 'nexssp/flow-editor-support',
    files: ['/runner/dist/a.zip', '/runner/dist/b.zip'],
    runCommand: github.runCommand,
    sleepFor: async () => assert.fail('the upload should succeed'),
    log: () => {},
  });
  const upload = github.calls.find(args => args[1] === 'upload');
  assert.ok(upload);
  assert.equal(upload.at(-1), '/runner/dist/b.zip');
  assert.deepEqual(result.uploaded, ['b.zip']);
  assert.equal(github.state.isDraft, false);
});

test('bounded retries still fail visibly after repeated API errors', async () => {
  const delays = [];
  await assert.rejects(
    publishRelease({
      tag: 'v0.6.7',
      repo: 'nexssp/flow-editor-support',
      files: ['/runner/dist/a.zip'],
      runCommand: () => { throw new Error('GitHub API returned HTTP 503'); },
      sleepFor: async milliseconds => delays.push(milliseconds),
      log: () => {},
      maxAttempts: 3,
    }),
    /after 3 attempts: GitHub API returned HTTP 503/,
  );
  assert.deepEqual(delays, [1000, 2000]);
});
