#!/usr/bin/env node
// secret-get — シークレットをマスク表示で点検する。
// 依存ゼロ (Node built-in + aws CLI)。生キーは一切出力しない。
//
// シークレット ID は /<project>/<team>/<name>。
//
// usage: node secret-get.mjs --project <p> --team <t> --name <n>
//        (--project は .claude-aws.json の "project" / 既定 "claude-aws" でも可)
// exit: 0 = OK / 2 = NOT_FOUND / 1 = error
import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';

function arg(name) {
  const i = process.argv.indexOf(name);
  return i >= 0 ? (process.argv[i + 1] ?? '') : undefined;
}

function configValue(key) {
  let dir = process.cwd();
  for (;;) {
    const p = path.join(dir, '.claude-aws.json');
    if (fs.existsSync(p)) {
      try {
        return JSON.parse(fs.readFileSync(p, 'utf-8'))[key];
      } catch {
        return undefined;
      }
    }
    const parent = path.dirname(dir);
    if (parent === dir) return undefined;
    dir = parent;
  }
}

const project = arg('--project') || configValue('project') || 'claude-aws';
const team = arg('--team') || configValue('team');
const name = arg('--name');

if (!team || !/^[a-z0-9][a-z0-9-]*$/.test(team)) {
  console.error('ERROR: --team <slug> が不正です (.claude-aws.json の team でも可)');
  process.exit(1);
}
if (!name || !/^[a-z0-9][a-z0-9._-]*$/.test(name)) {
  console.error('ERROR: --name <secret-name> が不正です');
  process.exit(1);
}

const secretId = `/${project}/${team}/${name}`;

/** 生値を出さないマスク。先頭 4 文字 + ****。 */
function mask(v) {
  if (typeof v !== 'string') return '(非文字列)';
  if (v.startsWith('_placeholder')) return '(placeholder 未投入)';
  if (v.length === 0) return '(空)';
  return `${v.slice(0, 4)}****`;
}

const got = spawnSync(
  'aws',
  ['secretsmanager', 'get-secret-value', '--secret-id', secretId, '--output', 'json'],
  { encoding: 'utf-8' },
);
if (got.status !== 0) {
  const err = (got.stderr ?? '').trim();
  if (/ResourceNotFoundException/.test(err)) {
    console.log('NOT_FOUND');
    console.log(`secret ${secretId} が存在しません。管理者に placeholder secret 作成を依頼してください。`);
    process.exit(2);
  }
  console.error(`ERROR: get-secret-value 失敗: ${err.split(/\r?\n/)[0]}`);
  process.exit(1);
}

let obj;
try {
  obj = JSON.parse(JSON.parse(got.stdout).SecretString);
} catch {
  console.error('ERROR: SecretString を JSON として解釈できませんでした');
  process.exit(1);
}

console.log(`secret: ${secretId}`);
console.log('--- fields (masked) ---');
for (const k of Object.keys(obj)) {
  console.log(`  ${k}: ${mask(obj[k])}`);
}

// 監査タグ
const desc = spawnSync(
  'aws',
  ['secretsmanager', 'describe-secret', '--secret-id', secretId, '--output', 'json'],
  { encoding: 'utf-8' },
);
if (desc.status === 0) {
  try {
    const tags = (JSON.parse(desc.stdout).Tags ?? []).reduce(
      (acc, t) => ((acc[t.Key] = t.Value), acc),
      {},
    );
    console.log('--- audit tags ---');
    console.log(`  last_updated_by: ${tags.last_updated_by ?? '(なし)'}`);
    console.log(`  last_updated_at: ${tags.last_updated_at ?? '(なし)'}`);
  } catch {
    /* タグ取得失敗は致命的でない */
  }
}
process.exit(0);
