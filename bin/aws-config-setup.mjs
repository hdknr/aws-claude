#!/usr/bin/env node
// aws-config-setup — 管理者から受け取った ~/.aws/config 用 snippet を安全に追記する。
// 依存ゼロ (Node built-in のみ)。SSO config snippet は profile 名 / start_url /
// account_id / role_name のみで生 secret は含まない前提。
//
// usage: node aws-config-setup.mjs --snippet-file <path> [--dry-run]
//        (snippet を貼り付けたファイルを渡す。tofu output aws_config_snippets の中身など)
//
// exit code:
//   0 = APPLIED または DRY_RUN
//   4 = DUPLICATE (既存と重複する section があり中断)
//   5 = PARSE_ERROR (snippet に section が無い / 読めない)
//   1 = その他エラー
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';

function arg(name) {
  const i = process.argv.indexOf(name);
  return i >= 0 ? (process.argv[i + 1] ?? '') : undefined;
}

const dryRun = process.argv.includes('--dry-run');
const snippetFile = arg('--snippet-file');

if (!snippetFile) {
  console.error('ERROR: --snippet-file <path> が必要です');
  process.exit(1);
}

let snippet;
try {
  snippet = fs.readFileSync(snippetFile, 'utf-8');
} catch (e) {
  console.error(`ERROR: snippet ファイルを読めません: ${e.message}`);
  process.exit(1);
}

/** ini の section ヘッダ ([profile x] / [sso-session y] / [default]) を抽出する。 */
function sections(text) {
  const out = [];
  for (const line of text.split(/\r?\n/)) {
    const m = /^\s*\[(.+?)\]\s*$/.exec(line);
    if (m && m[1]) out.push(m[1].trim());
  }
  return out;
}

const snippetSections = sections(snippet);
if (snippetSections.length === 0) {
  console.log('PARSE_ERROR');
  console.log('snippet に [profile ...] / [sso-session ...] セクションが見つかりません。');
  process.exit(5);
}

// ~/.aws/config パス解決 (AWS_CONFIG_FILE 優先、無ければ OS 既定)。os.homedir() が全 OS 対応。
const configPath =
  process.env.AWS_CONFIG_FILE && process.env.AWS_CONFIG_FILE.trim()
    ? process.env.AWS_CONFIG_FILE
    : path.join(os.homedir(), '.aws', 'config');

const existed = fs.existsSync(configPath);
const existing = existed ? fs.readFileSync(configPath, 'utf-8') : '';
const existingSections = new Set(sections(existing));

const duplicates = snippetSections.filter((s) => existingSections.has(s));
if (duplicates.length > 0) {
  console.log('DUPLICATE');
  console.log(`既に ~/.aws/config に存在する section: ${duplicates.join(', ')}`);
  console.log('この skill は既存定義を上書きしません。重複を解消してから再実行してください。');
  process.exit(4);
}

if (dryRun) {
  console.log('DRY_RUN');
  console.log(`config path: ${configPath}`);
  console.log(`追記予定の section: ${snippetSections.join(', ')}`);
  process.exit(0);
}

fs.mkdirSync(path.dirname(configPath), { recursive: true });

let backupPath = null;
if (existed) {
  const ts = new Date().toISOString().replace(/[:.]/g, '-');
  backupPath = `${configPath}.bak.${ts}`;
  fs.copyFileSync(configPath, backupPath);
}

// 追記 (既存末尾に改行を保証してから snippet を足す)
const sep = existing.length === 0 || existing.endsWith('\n') ? '' : '\n';
const body = snippet.endsWith('\n') ? snippet : `${snippet}\n`;
fs.appendFileSync(configPath, `${sep}${existing.length ? '\n' : ''}${body}`);

console.log('APPLIED');
console.log(`config path: ${configPath}`);
if (backupPath) console.log(`backup: ${backupPath}`);
console.log(`追記した section: ${snippetSections.join(', ')}`);

const lp = spawnSync('aws', ['configure', 'list-profiles'], { encoding: 'utf-8' });
if (lp.status === 0) {
  console.log('--- aws configure list-profiles ---');
  console.log((lp.stdout ?? '').trim());
} else {
  console.log('(注意: aws configure list-profiles を実行できませんでした。aws CLI を確認してください)');
}
process.exit(0);
