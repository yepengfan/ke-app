// 等苹果处理完刚上传的包，把结果写进 RELEASE_DIR/<平台>-processing。最多等 45 分钟。
// 用法：node scripts/wait-for-testflight.mjs iOS macOS，只在 .github/workflows/release.yml 里能跑。
import { createPrivateKey, sign } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { setTimeout } from 'node:timers/promises';

const { GITHUB_ACTIONS, GITHUB_EVENT_NAME, GITHUB_REF, GITHUB_WORKFLOW_REF, RELEASE_MODE } = process.env;
if (GITHUB_ACTIONS !== 'true' || GITHUB_EVENT_NAME !== 'push' || RELEASE_MODE !== 'release' ||
    !/^refs\/tags\/v[0-9]+\.[0-9]+\.[0-9]+$/.test(GITHUB_REF) ||
    GITHUB_WORKFLOW_REF !== `yepengfan/ke-app/.github/workflows/release.yml@${GITHUB_REF}`) {
  console.error('error: processing is only checked for a release from a vX.Y.Z tag, see docs/release.md');
  process.exit(1);
}

const {
  ASC_KEY_PATH, ASC_KEY_ID, ASC_ISSUER_ID, BUILD_NUMBER, MARKETING_VERSION, RELEASE_DIR,
} = process.env;
const platformCodes = { iOS: 'IOS', macOS: 'MAC_OS' };
const platforms = process.argv.slice(2);
const deadline = Date.now() + 45 * 60_000;
const bundleID = 'com.yepengfan.ke';

if (!ASC_KEY_PATH || !ASC_KEY_ID || !ASC_ISSUER_ID || !BUILD_NUMBER || !MARKETING_VERSION ||
    !RELEASE_DIR || !platforms.length || platforms.some(platform => !Object.hasOwn(platformCodes, platform))) {
  console.error('error: missing key, version details or platform');
  process.exit(1);
}

const key = createPrivateKey(readFileSync(ASC_KEY_PATH));

function authorization() {
  const now = Math.floor(Date.now() / 1000);
  const encode = value => Buffer.from(JSON.stringify(value)).toString('base64url');
  const header = encode({ alg: 'ES256', kid: ASC_KEY_ID, typ: 'JWT' });
  const claims = encode({ iss: ASC_ISSUER_ID, iat: now, exp: now + 300, aud: 'appstoreconnect-v1' });
  const message = `${header}.${claims}`;
  const signature = sign('sha256', Buffer.from(message), { key, dsaEncoding: 'ieee-p1363' });
  return `Bearer ${message}.${signature.toString('base64url')}`;
}

async function list(resource, parameters) {
  const url = new URL(`https://api.appstoreconnect.apple.com/v1/${resource}`);
  url.search = new URLSearchParams(parameters);
  const headers = { Authorization: authorization(), Accept: 'application/json' };
  while (Date.now() < deadline) {
    let response;
    try {
      response = await fetch(url, { headers, signal: AbortSignal.timeout(20_000) });
    } catch {
      console.log(`Could not reach ${resource}, trying again`);
    }
    if (response?.ok) {
      const { data } = await response.json();
      if (!Array.isArray(data)) throw new Error(`Unexpected App Store Connect ${resource} response`);
      return data;
    }
    if (response) {
      await response.body?.cancel();
      const message = `The ${resource} request returned HTTP ${response.status}`;
      if (response.status !== 429 && response.status < 500) throw new Error(message);
      console.log(`${message}, trying again`);
    }
    await setTimeout(30_000);
    headers.Authorization = authorization();
  }
  throw new Error('Timed out contacting App Store Connect');
}

function report(platform, status) {
  writeFileSync(join(RELEASE_DIR, `${platform}-processing`), `${status}\n`);
  console.log(`${platform}: ${status}`);
}

async function waitForBuild(appID, platform) {
  const parameters = {
    'filter[app]': appID,
    'filter[version]': BUILD_NUMBER,
    'filter[preReleaseVersion.version]': MARKETING_VERSION,
    'filter[preReleaseVersion.platform]': platformCodes[platform],
    'fields[builds]': 'processingState,buildAudienceType',
  };
  const words = { PROCESSING: 'Processing', VALID: 'Ready to test', FAILED: 'Processing failed', INVALID: 'Rejected' };
  let last;
  while (Date.now() < deadline) {
    const builds = await list('builds', parameters);
    if (builds.length > 1) throw new Error('More than one build matched');
    const state = builds.length ? builds[0].attributes?.processingState : undefined;
    if (builds.length && !Object.hasOwn(words, state)) throw new Error('Unknown processing state');
    if (state === 'VALID' && builds[0].attributes.buildAudienceType !== 'INTERNAL_ONLY') {
      throw new Error('App Store Connect did not mark the build as internal only');
    }
    const status = words[state] ?? 'Waiting for Apple to receive it';
    if (status !== last) report(platform, last = status);
    if (state === 'VALID') return true;
    if (state === 'FAILED' || state === 'INVALID') return false;
    await setTimeout(30_000);
  }
  report(platform, 'Still not processed after 45 minutes');
  return false;
}

try {
  const apps = await list('apps', { 'filter[bundleId]': bundleID, 'fields[apps]': 'bundleId' });
  const app = apps.find(app => app.attributes?.bundleId === bundleID);
  if (!app) throw new Error(`App Store Connect has no app for ${bundleID}`);
  const results = await Promise.all(platforms.map(async platform => {
    try {
      return await waitForBuild(app.id, platform);
    } catch (error) {
      report(platform, 'Unknown');
      console.error(`error: ${error.message}`);
      return false;
    }
  }));
  if (results.includes(false)) process.exitCode = 1;
} catch (error) {
  for (const platform of platforms) report(platform, 'Unknown');
  console.error(`error: ${error.message}`);
  process.exitCode = 1;
}
