#!/usr/bin/env node
/**
 * 静默异常门禁。
 *
 * 规则：空的 catch / .catch 必须显式标注理由，否则视为未处理的静默失败。
 *
 *   } catch (error) {
 *   }                                    // ❌ 未标注
 *
 *   // silent-ok: ResultSet.close 失败无需处理
 *   } catch (error) {
 *   }                                    // ✅ 已标注
 *
 * 用法：
 *   node scripts/check-silent-catch.mjs --report   只输出清单，退出码 0
 *   node scripts/check-silent-catch.mjs --check    发现未标注站点时退出码 1
 *
 * 说明：只识别行首 `}` 后的 catch 与行首 `.catch(`，避免把字符串里的
 * catch 关键字误判；检测为保守实现，宁可漏报不可误报。
 */
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { join, relative } from 'node:path';

const ROOT = process.cwd();
const ETS_ROOT = join(ROOT, 'entry', 'src', 'main', 'ets');
const REPORT_ONLY = process.argv.includes('--report');
const MARKER = /\/\/\s*silent-ok:\s*\S.{7,}/;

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

/** 去掉注释但保留字符位置，便于用同一索引回查原始行。 */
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

function findMatchingChar(source, openIndex, openChar, closeChar) {
  let depth = 0;
  for (let i = openIndex; i < source.length; i++) {
    const ch = source[i];
    if (ch === openChar) {
      depth++;
    } else if (ch === closeChar) {
      depth--;
      if (depth === 0) {
        return i;
      }
    }
  }
  return -1;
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

/** 标记只认 catch 所在行或上一行，避免整文件豁免。 */
function hasMarker(source, index) {
  const lineStart = source.lastIndexOf('\n', index) + 1;
  const lineEnd = source.indexOf('\n', index);
  const current = source.slice(lineStart, lineEnd < 0 ? source.length : lineEnd);
  if (MARKER.test(current)) {
    return true;
  }
  if (lineStart === 0) {
    return false;
  }
  const prevStart = source.lastIndexOf('\n', lineStart - 2) + 1;
  const previous = source.slice(prevStart, lineStart - 1);
  return MARKER.test(previous);
}

function collectSites(source) {
  const stripped = stripComments(source);
  const sites = [];

  const catchPattern = /\}\s*catch\s*(?:\([^)]*\))?\s*\{/g;
  let match;
  while ((match = catchPattern.exec(stripped)) !== null) {
    const open = match.index + match[0].length - 1;
    const close = findMatchingChar(stripped, open, '{', '}');
    if (close < 0) {
      continue;
    }
    if (stripped.slice(open + 1, close).trim().length === 0) {
      sites.push({ index: match.index + match[0].indexOf('catch'), kind: 'catch' });
    }
  }

  const promisePattern = /\.catch\s*\(/g;
  while ((match = promisePattern.exec(stripped)) !== null) {
    const parenOpen = match.index + match[0].length - 1;
    const parenClose = findMatchingChar(stripped, parenOpen, '(', ')');
    if (parenClose < 0) {
      continue;
    }
    const args = stripped.slice(parenOpen + 1, parenClose);
    const arrow = args.indexOf('=>');
    if (arrow < 0) {
      continue;
    }
    let cursor = arrow + 2;
    while (cursor < args.length && /\s/.test(args[cursor])) {
      cursor++;
    }
    if (args[cursor] !== '{') {
      continue;
    }
    const open = parenOpen + 1 + cursor;
    const close = findMatchingChar(stripped, open, '{', '}');
    if (close < 0) {
      continue;
    }
    if (stripped.slice(open + 1, close).trim().length === 0) {
      sites.push({ index: match.index, kind: '.catch' });
    }
  }

  return sites;
}

const files = walk(ETS_ROOT);
const unmarked = [];
const marked = [];
let siteCount = 0;

for (const full of files) {
  const rel = relative(ROOT, full).replaceAll('\\', '/');
  const source = readFileSync(full, 'utf8');
  for (const site of collectSites(source)) {
    siteCount++;
    const line = lineNumberOf(source, site.index);
    if (hasMarker(source, site.index)) {
      marked.push({ rel, line, kind: site.kind });
    } else {
      unmarked.push({ rel, line, kind: site.kind });
    }
  }
}

console.log(`Silent catch report: ${files.length} file(s), ${siteCount} empty site(s), ` +
  `${marked.length} marked, ${unmarked.length} unmarked.`);

if (unmarked.length > 0) {
  console.log('');
  console.log('Unmarked:');
  for (const item of unmarked) {
    console.log(`  - ${item.rel}:${item.line}: empty ${item.kind}`);
  }
}

if (!REPORT_ONLY && unmarked.length > 0) {
  console.error('');
  console.error('Silent catch check failed: add a // silent-ok: <reason> marker or log the failure.');
  process.exit(1);
}

if (REPORT_ONLY) {
  console.log('');
  console.log('Report only: exit code 0.');
}
