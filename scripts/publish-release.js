'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');

function errorText(error) {
  const stderr = Buffer.isBuffer(error && error.stderr)
    ? error.stderr.toString('utf8')
    : (error && error.stderr) || '';
  const stdout = Buffer.isBuffer(error && error.stdout)
    ? error.stdout.toString('utf8')
    : (error && error.stdout) || '';
  return [stderr, stdout, error && error.message].filter(Boolean).join('\n').trim();
}

function runGh(args) {
  try {
    return execFileSync('gh', args, {
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'pipe'],
    });
  } catch (error) {
    const detail = errorText(error);
    if (detail) error.message = detail;
    throw error;
  }
}

function readRelease(runCommand, tag, repo) {
  let output;
  try {
    output = runCommand([
      'release', 'view', tag,
      '--repo', repo,
      '--json', 'isDraft,assets',
    ]);
  } catch (error) {
    if (/HTTP 404|not found|no release found/i.test(errorText(error))) return null;
    throw error;
  }

  let release;
  try {
    release = JSON.parse(output);
  } catch (error) {
    throw new Error(`GitHub CLI returned invalid release JSON for ${tag}: ${error.message}`, { cause: error });
  }
  if (!release || typeof release.isDraft !== 'boolean' || !Array.isArray(release.assets)) {
    throw new Error(`GitHub CLI returned incomplete release data for ${tag}`);
  }
  return release;
}

function sleep(milliseconds) {
  return new Promise(resolve => setTimeout(resolve, milliseconds));
}

async function publishRelease({
  tag,
  repo,
  files,
  runCommand = runGh,
  sleepFor = sleep,
  log = () => {},
  maxAttempts = 8,
  initialDelayMs = 1000,
  maxDelayMs = 30000,
}) {
  if (!tag) throw new Error('RELEASE_TAG is required');
  if (!repo) throw new Error('GITHUB_REPOSITORY is required');
  if (!Array.isArray(files) || files.length === 0) throw new Error('At least one release asset is required');
  if (!Number.isInteger(maxAttempts) || maxAttempts < 1) throw new Error('maxAttempts must be a positive integer');

  const names = files.map(file => path.basename(file));
  if (new Set(names).size !== names.length) throw new Error('Release asset filenames must be unique');

  for (let attempt = 1; attempt <= maxAttempts; attempt += 1) {
    try {
      let release = readRelease(runCommand, tag, repo);
      if (!release) {
        log(`Creating draft release ${tag} with generated notes.`);
        runCommand([
          'release', 'create', tag,
          '--repo', repo,
          '--verify-tag',
          '--generate-notes',
          '--draft',
        ]);
        release = readRelease(runCommand, tag, repo);
        if (!release) throw new Error(`Release ${tag} was not visible after creation`);
      }

      const uploaded = new Set(release.assets.map(asset => asset.name));
      const missingFiles = files.filter(file => !uploaded.has(path.basename(file)));
      if (missingFiles.length > 0) {
        log(`Uploading ${missingFiles.length} missing release asset(s) for ${tag}.`);
        // Do not use --clobber: GitHub's CLI deletes the prior asset before
        // uploading its replacement, so a transient failure could lose it.
        runCommand(['release', 'upload', tag, '--repo', repo, ...missingFiles]);
      }

      release = readRelease(runCommand, tag, repo);
      if (!release) throw new Error(`Release ${tag} was not visible after asset upload`);
      if (release.isDraft) {
        log(`Publishing draft release ${tag}.`);
        runCommand(['release', 'edit', tag, '--repo', repo, '--draft=false']);
      }
      return { attempts: attempt, uploaded: missingFiles.map(file => path.basename(file)) };
    } catch (error) {
      if (attempt === maxAttempts) {
        throw new Error(`Failed to publish GitHub release ${tag} after ${maxAttempts} attempts: ${errorText(error)}`, {
          cause: error,
        });
      }
      const delayMs = Math.min(initialDelayMs * (2 ** (attempt - 1)), maxDelayMs);
      log(`Release publish attempt ${attempt}/${maxAttempts} failed: ${errorText(error)}. Retrying in ${delayMs} ms.`);
      await sleepFor(delayMs);
    }
  }
  throw new Error(`Failed to publish GitHub release ${tag}`);
}

function releaseAssets(directory) {
  const resolved = path.resolve(directory);
  return fs.readdirSync(resolved, { withFileTypes: true })
    .filter(entry => entry.isFile())
    .map(entry => path.join(resolved, entry.name))
    .sort();
}

async function main() {
  const [directory = 'dist'] = process.argv.slice(2);
  if (!process.env.GH_TOKEN) throw new Error('GH_TOKEN is required to publish a GitHub release');
  const result = await publishRelease({
    tag: process.env.RELEASE_TAG,
    repo: process.env.GITHUB_REPOSITORY,
    files: releaseAssets(directory),
    maxAttempts: Number(process.env.GH_RELEASE_MAX_ATTEMPTS || 8),
    log: message => console.log(message),
  });
  console.log(`Published GitHub release ${process.env.RELEASE_TAG} in ${result.attempts} attempt(s).`);
}

if (require.main === module) {
  main().catch(error => {
    console.error(error.message);
    process.exitCode = 1;
  });
}

module.exports = { publishRelease, readRelease, releaseAssets };
