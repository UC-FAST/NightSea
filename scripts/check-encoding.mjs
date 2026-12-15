#!/usr/bin/env node
/**
 * 源码编码门禁：禁止 `.ets` / `.ts` 中出现 Unicode 替换字符 U+FFFD（`\uFFFD`）。
 *
 * 出现该字符说明文件曾被以错误编码读写，注释或字符串会变成乱码（`�?`）。
 *
 * 用法：node scripts/check-encoding.mjs
 * 退出码：0 = 通过，1 = 发现乱码。
 */
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { join, relative } from 'node:path';

const ROOT = process.cwd();
const TARGET_ROOTS = [
  join(ROOT, 'entry', 'src', 'main', 'ets'),
  join(ROOT, 'entry', 'src', 'test')
];
const EXTENSIONS = ['.ets', '.ts'];
const REPLACEMENT_CHAR = '\uFFFD';

function walk(dir) {
  const out = [];
  for (const name of readdirSync(dir)) {
    const full = join(dir, name);
    const stat = statSync(full);
    if (stat.isDirectory()) {
      out.push(...walk(full));
    } else if (EXTENSIONS.some((ext) => name.endsWith(ext))) {
      out.push(full);
    }
  }
  return out;
}

const hits = [];
let scanned = 0;

for (const targetRoot of TARGET_ROOTS) {
  let files = [];
  try {
    files = walk(targetRoot);
  } catch (err) {
    console.error(`Encoding check failed to read ${relative(ROOT, targetRoot)}: ${err.message}`);
    process.exit(1);
  }
  for (const file of files) {
    scanned++;
    const lines = readFileSync(file, 'utf8').split(/\r?\n/);
    for (let i = 0; i < lines.length; i++) {
      const text = lines[i];
      if (text.includes(REPLACEMENT_CHAR)) {
        const column = text.indexOf(REPLACEMENT_CHAR) + 1;
        hits.push({
          file: relative(ROOT, file).replace(/\\/g, '/'),
          line: i + 1,
          column,
          text: text.trim().slice(0, 120)
        });
      }
    }
  }
}

if (hits.length > 0) {
  for (const hit of hits) {
    console.log(`${hit.file}:${hit.line}:${hit.column} ${hit.text}`);
  }
  console.log(`Encoding check failed: ${hits.length} line(s) with U+FFFD in ${scanned} file(s).`);
  process.exit(1);
}

console.log(`Encoding check passed: ${scanned} file(s), 0 U+FFFD.`);
process.exit(0);
