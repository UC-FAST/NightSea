#!/usr/bin/env node
/**
 * V1/V2 混用门禁。
 *
 * 规则：
 * - App UI / Widget UI 只允许 @ComponentV2，不允许 @Component。
 * - 禁止 V1 状态装饰器：@State/@Prop/@Link/@ObjectLink/@Observed/
 *   @StorageProp/@StorageLink/@Provide/@Consume/@Watch。
 * - 禁止 LocalStorage 与 AppStorage（Widget 已迁 V2，按变量名接收 updateForm 数据）。
 *
 * 注释会被剥离后再检查；字符串里的装饰器文本不在本门禁范围。
 *
 * 用法：
 *   node scripts/check-v1-v2.mjs --report   只输出清单，退出码 0
 *   node scripts/check-v1-v2.mjs --check    发现问题时退出码 1
 */
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { join, relative } from 'node:path';

const ROOT = process.cwd();
const ETS_ROOT = join(ROOT, 'entry', 'src', 'main', 'ets');
const REPORT_ONLY = process.argv.includes('--report');

const FORBIDDEN = [
  { name: '@Component', pattern: /@Component\b/ },
  { name: '@State', pattern: /@State\b/ },
  { name: '@Prop', pattern: /@Prop\b/ },
  { name: '@Link', pattern: /@Link\b/ },
  { name: '@ObjectLink', pattern: /@ObjectLink\b/ },
  { name: '@Observed', pattern: /@Observed\b/ },
  { name: '@StorageProp', pattern: /@StorageProp\b/ },
  { name: '@StorageLink', pattern: /@StorageLink\b/ },
  { name: '@Provide', pattern: /@Provide\b/ },
  { name: '@Consume', pattern: /@Consume\b/ },
  { name: '@Watch', pattern: /@Watch\b/ },
  { name: '@LocalStorageProp', pattern: /@LocalStorageProp\b/ },
  { name: '@LocalStorageLink', pattern: /@LocalStorageLink\b/ },
  { name: 'LocalStorage', pattern: /\bLocalStorage\b/ },
  { name: 'AppStorage', pattern: /\bAppStorage\b/ }
];

function walk(dir) {
  const out = [];
  for (const name of readdirSync(dir)) {
    const full = join(dir, name);
    const stat = statSync(full);
    if (stat.isDirectory()) {
      out.push(...walk(full));
    } else if (name.endsWith('.ets')) {
      out.push(full);
    }
  }
  return out;
}

/** 去注释但保留字符位置，行号仍按原文计算。 */
function stripComments(source) {
  let result = '';
  let i = 0;
  let lineComment = false;
  let blockComment = false;
  while (i < source.length) {
    const ch = source[i];
    const next = source[i + 1];
    if (lineComment) {
      if (ch === '\n') {
        lineComment = false;
        result += ch;
      } else {
        result += ' ';
      }
      i++;
      continue;
    }
    if (blockComment) {
      if (ch === '*' && next === '/') {
        blockComment = false;
        result += '  ';
        i += 2;
      } else {
        result += ch === '\n' ? '\n' : ' ';
        i++;
      }
      continue;
    }
    if (ch === '/' && next === '/') {
      lineComment = true;
      result += '  ';
      i += 2;
      continue;
    }
    if (ch === '/' && next === '*') {
      blockComment = true;
      result += '  ';
      i += 2;
      continue;
    }
    result += ch;
    i++;
  }
  return result;
}

function lineNumberOf(source, index) {
  let line = 1;
  for (let i = 0; i < index && i < source.length; i++) {
    if (source[i] === '\n') {
      line++;
    }
  }
  return line;
}

const files = walk(ETS_ROOT);
const violations = [];

for (const full of files) {
  const rel = relative(ROOT, full).replaceAll('\\', '/');
  const source = readFileSync(full, 'utf8');
  const stripped = stripComments(source);
  for (const rule of FORBIDDEN) {
    rule.pattern.lastIndex = 0;
    let match;
    while ((match = rule.pattern.exec(stripped)) !== null) {
      violations.push({
        rel,
        line: lineNumberOf(stripped, match.index),
        rule: rule.name
      });
    }
  }
}

console.log(`V1/V2 report: ${files.length} file(s), ${violations.length} violation(s).`);

if (violations.length > 0) {
  for (const item of violations) {
    console.log(`  - ${item.rel}:${item.line}: ${item.rule}`);
  }
}

if (!REPORT_ONLY && violations.length > 0) {
  console.error('');
  console.error('V1/V2 check failed: migrate to @ComponentV2/@Param/@Local/@Event/@Monitor.');
  process.exit(1);
}

if (REPORT_ONLY) {
  console.log('');
  console.log('Report only: exit code 0.');
}
