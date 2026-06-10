#!/usr/bin/env node
// secret-set — シークレットを対話的に安全更新する。
// 依存ゼロ (Node built-in + aws CLI)。
//
// セキュリティ:
//  - 値は echo-off (伏字) で stdin から直接受け取る。argv にも端末履歴にも残さない。
//  - PutSecretValue へは一時ファイル (0600) 経由 file:// で渡し、プロセス一覧露出を避ける。
//  - 既存 secret の値更新のみ。新規作成 (CreateSecret) はしない (= bootstrap は管理者の責務)。
//
// シークレット ID は /<project>/<team>/<name>。投入するキーは --keys で指定 (カンマ区切り)。
//
// usage: node secret-set.mjs --project <p> --team <t> --name <n> --keys k1,k2,...
//        (--project / --team は .claude-aws.json でも可)
// exit: 0=UPDATED / 2=NOT_FOUND / 6=SCHEMA_ERROR / 1=error
import fs from 'node:fs';
import os from 'node:os';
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
const keysArg = arg('--keys') || '';
const keys = keysArg.split(',').map((s) => s.trim()).filter(Boolean);

if (!team || !/^[a-z0-9][a-z0-9-]*$/.test(team)) {
  console.error('ERROR: --team <slug> が不正です');
  process.exit(1);
}
if (!name || !/^[a-z0-9][a-z0-9._-]*$/.test(name)) {
  console.error('ERROR: --name <secret-name> が不正です');
  process.exit(1);
}
if (keys.length === 0) {
  console.error('ERROR: --keys k1,k2,... で投入するキーを 1 つ以上指定してください');
  process.exit(1);
}
if (!process.stdin.isTTY) {
  console.error('ERROR: 対話 (TTY) で実行してください。値を安全に伏字入力するため非 TTY では実行しません。');
  process.exit(1);
}

const secretId = `/${project}/${team}/${name}`;

const ENTER = /^[\r\n]$/;
const EOF = String.fromCharCode(4); // Ctrl-D
const ETX = String.fromCharCode(3); // Ctrl-C
const DEL = String.fromCharCode(127);
const BS = '\b';

// echo-off の伏字入力。raw mode で 1 文字ずつ受け、画面には * を出す。
function promptHidden(query) {
  return new Promise((resolve) => {
    const stdin = process.stdin;
    process.stdout.write(query);
    stdin.resume();
    stdin.setRawMode(true);
    let input = '';
    const onData = (buf) => {
      const ch = buf.toString('utf-8');
      if (ENTER.test(ch) || ch === EOF) {
        stdin.setRawMode(false);
        stdin.removeListener('data', onData);
        stdin.pause();
        process.stdout.write('\n');
        resolve(input);
      } else if (ch === ETX) {
        stdin.setRawMode(false);
        process.stdout.write('\n');
        process.exit(130);
      } else if (ch === DEL || ch === BS) {
        if (input.length > 0) {
          input = input.slice(0, -1);
          process.stdout.write('\b \b');
        }
      } else {
        input += ch;
        process.stdout.write('*');
      }
    };
    stdin.on('data', onData);
  });
}

function aws(args) {
  return spawnSync('aws', args, { encoding: 'utf-8' });
}

// 1. 既存 secret 確認 (新規作成はしない)
const desc = aws(['secretsmanager', 'describe-secret', '--secret-id', secretId, '--output', 'json']);
if (desc.status !== 0) {
  if (/ResourceNotFoundException/.test(desc.stderr ?? '')) {
    console.log('NOT_FOUND');
    console.log(`secret ${secretId} が存在しません。管理者に placeholder 作成を依頼してください (この skill は新規作成しません)。`);
    process.exit(2);
  }
  console.error(`ERROR: describe-secret 失敗: ${(desc.stderr ?? '').split(/\r?\n/)[0]}`);
  process.exit(1);
}

console.log(`secret: ${secretId}`);
console.log('各キーの値を入力してください (入力は伏字、Enter で確定、空で skip)。');

const obj = {};
for (const field of keys) {
  // eslint-disable-next-line no-await-in-loop
  const val = await promptHidden(`  ${field}: `);
  if (val.length > 0) obj[field] = val;
}

// 2. 検証 (1 つも入力が無ければエラー)
if (Object.keys(obj).length === 0) {
  console.log('SCHEMA_ERROR');
  console.log('値が 1 つも入力されませんでした。');
  process.exit(6);
}

// 3. 一時ファイル (0600) 経由で PutSecretValue (argv に値を載せない)
const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'claude-aws-secret-'));
const tmpFile = path.join(tmpDir, 'value.json');
try {
  fs.writeFileSync(tmpFile, JSON.stringify(obj), { mode: 0o600 });
  const put = aws([
    'secretsmanager',
    'put-secret-value',
    '--secret-id',
    secretId,
    '--secret-string',
    `file://${tmpFile}`,
    '--output',
    'json',
  ]);
  if (put.status !== 0) {
    console.error(`ERROR: put-secret-value 失敗: ${(put.stderr ?? '').split(/\r?\n/)[0]}`);
    process.exit(1);
  }
} finally {
  try {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  } catch {
    /* noop */
  }
}

// 4. 監査タグ (last_updated_by = CallerIdentity ARN, last_updated_at = ISO8601)
let who = 'unknown';
const id = aws(['sts', 'get-caller-identity', '--output', 'json']);
if (id.status === 0) {
  try {
    who = JSON.parse(id.stdout).Arn ?? 'unknown';
  } catch {
    /* noop */
  }
}
const nowIso = new Date().toISOString();
const tag = aws([
  'secretsmanager',
  'tag-resource',
  '--secret-id',
  secretId,
  '--tags',
  `Key=last_updated_by,Value=${who}`,
  `Key=last_updated_at,Value=${nowIso}`,
]);
if (tag.status !== 0) {
  console.log('(注意: 値は更新しましたが監査タグの付与に失敗しました)');
}

console.log('UPDATED');
console.log(`fields: ${Object.keys(obj).join(', ')}`);
console.log(`last_updated_by: ${who}`);
console.log(`last_updated_at: ${nowIso}`);
console.log('→ secret-get.mjs でマスク表示で点検してください。');
process.exit(0);
