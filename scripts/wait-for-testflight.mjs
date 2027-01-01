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
  console.error('error: 只有推 vX.Y.Z 标签的发版才查处理结果，见 docs/release.md');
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
  console.error('error: 缺少密钥、版本信息或平台');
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
      console.log(`查询 ${resource} 没有连上，稍后再试`);
    }
    if (response?.ok) {
      const { data } = await response.json();
      if (!Array.isArray(data)) throw new Error(`App Store Connect 返回的 ${resource} 看不懂`);
      return data;
    }
    if (response) {
      await response.body?.cancel();
      const message = `查询 ${resource} 返回 HTTP ${response.status}`;
      if (response.status !== 429 && response.status < 500) throw new Error(message);
      console.log(`${message}，稍后再试`);
    }
    await setTimeout(30_000);
    headers.Authorization = authorization();
  }
  throw new Error('连不上 App Store Connect，已超时');
}

function report(platform, status) {
  writeFileSync(join(RELEASE_DIR, `${platform}-processing`), `${status}\n`);
  console.log(`${platform}：${status}`);
}

async function waitForBuild(appID, platform) {
  const parameters = {
    'filter[app]': appID,
    'filter[version]': BUILD_NUMBER,
    'filter[preReleaseVersion.version]': MARKETING_VERSION,
    'filter[preReleaseVersion.platform]': platformCodes[platform],
    'fields[builds]': 'processingState,buildAudienceType',
  };
  const words = { PROCESSING: '处理中', VALID: '可以测试', FAILED: '处理失败', INVALID: '被退回' };
  let last;
  while (Date.now() < deadline) {
    const builds = await list('builds', parameters);
    if (builds.length > 1) throw new Error('找到了不止一个同样的构建');
    const state = builds.length ? builds[0].attributes?.processingState : undefined;
    if (builds.length && !Object.hasOwn(words, state)) throw new Error('不认识的处理状态');
    if (state === 'VALID' && builds[0].attributes.buildAudienceType !== 'INTERNAL_ONLY') {
      throw new Error('App Store Connect 没有把这个构建标成仅限内部测试');
    }
    const status = words[state] ?? '等苹果收到';
    if (status !== last) report(platform, last = status);
    if (state === 'VALID') return true;
    if (state === 'FAILED' || state === 'INVALID') return false;
    await setTimeout(30_000);
  }
  report(platform, '等了 45 分钟还没处理完');
  return false;
}

try {
  const apps = await list('apps', { 'filter[bundleId]': bundleID, 'fields[apps]': 'bundleId' });
  const app = apps.find(app => app.attributes?.bundleId === bundleID);
  if (!app) throw new Error(`App Store Connect 里没有 ${bundleID} 这个 app`);
  const results = await Promise.all(platforms.map(async platform => {
    try {
      return await waitForBuild(app.id, platform);
    } catch (error) {
      report(platform, '没查到结果');
      console.error(`error: ${error.message}`);
      return false;
    }
  }));
  if (results.includes(false)) process.exitCode = 1;
} catch (error) {
  for (const platform of platforms) report(platform, '没查到结果');
  console.error(`error: ${error.message}`);
  process.exitCode = 1;
}
