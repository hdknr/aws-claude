#!/usr/bin/env node
// sso-check — AWS SSO セッションの有効性と AWS_PROFILE の整合を検証する。
// 依存ゼロ (Node built-in + aws CLI)。生クレデンシャルは扱わず caller identity のみ表示。
//
// .claude-aws.json に "profile" があれば、それを期待 profile として扱い、AWS_PROFILE 未設定
// なら export を案内 + その profile で検証する。
//
// usage: node sso-check.mjs
// exit code:
//   0 = OK (セッション有効)
//   2 = NEEDS_LOGIN (期限切れ / 未ログイン)
//   3 = PROFILE_MISMATCH (期待 profile が list-profiles に無い)
import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';

function aws(args) {
  const res = spawnSync('aws', args, { encoding: 'utf-8' });
  return {
    status: res.status ?? 1,
    stdout: (res.stdout ?? '').trim(),
    stderr: (res.stderr ?? '').trim(),
  };
}

// カレントから上方向に .claude-aws.json を探して profile を読む。
function configProfile() {
  let dir = process.cwd();
  for (;;) {
    const p = path.join(dir, '.claude-aws.json');
    if (fs.existsSync(p)) {
      try {
        const prof = JSON.parse(fs.readFileSync(p, 'utf-8')).profile;
        return typeof prof === 'string' && prof.trim() ? prof.trim() : undefined;
      } catch {
        return undefined;
      }
    }
    const parent = path.dirname(dir);
    if (parent === dir) return undefined;
    dir = parent;
  }
}

const envProfile = process.env.AWS_PROFILE ?? '';
const desired = configProfile();

if (desired && !envProfile) {
  console.log(`NOTE: AWS_PROFILE 未設定。.claude-aws.json の profile="${desired}" を使います。`);
  console.log(`恒久化するには次を実行してください: export AWS_PROFILE=${desired}`);
} else if (desired && envProfile && desired !== envProfile) {
  console.log(`WARN: AWS_PROFILE="${envProfile}" が .claude-aws.json の profile="${desired}" と一致しません。`);
}

const effective = envProfile || desired || '';

if (effective) {
  const lp = aws(['configure', 'list-profiles']);
  if (lp.status === 0) {
    const profiles = lp.stdout.split(/\r?\n/).map((s) => s.trim()).filter(Boolean);
    if (!profiles.includes(effective)) {
      console.log('PROFILE_MISMATCH');
      console.log(`profile "${effective}" が ~/.aws/config に見つかりません。`);
      console.log(`既知の profile: ${profiles.join(', ') || '(なし)'}`);
      console.log('→ aws-config-setup.mjs で ~/.aws/config を整備してください。');
      process.exit(3);
    }
  }
}

const stsArgs = ['sts', 'get-caller-identity', '--output', 'json'];
if (!envProfile && effective) stsArgs.push('--profile', effective);
const id = aws(stsArgs);
if (id.status !== 0) {
  console.log('NEEDS_LOGIN');
  console.log('AWS セッションが無効または期限切れです。次でログインしてください:');
  console.log(`  aws sso login --profile ${effective || '<profile>'}`);
  if (id.stderr) console.log(`(detail: ${id.stderr.split(/\r?\n/)[0]})`);
  process.exit(2);
}

let account = '?';
let arn = '?';
try {
  const j = JSON.parse(id.stdout);
  account = j.Account ?? '?';
  arn = j.Arn ?? '?';
} catch {
  /* OK 判定は維持 */
}

console.log('OK');
console.log(`AWS_PROFILE: ${envProfile || '(未設定)'}`);
console.log(`profile (effective): ${effective || '(default)'}`);
console.log(`Account: ${account}`);
console.log(`ARN: ${arn}`);
if (desired && !envProfile) {
  console.log(`HINT: export AWS_PROFILE=${desired} を実行しておくと以降の操作が安定します。`);
}
process.exit(0);
