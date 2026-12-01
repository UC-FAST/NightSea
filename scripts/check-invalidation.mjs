#!/usr/bin/env node
/**
 * 失效机制源码门禁。
 *
 * 规则：
 * 1. UI 域版本号只能出现在允许的 bump 方法里；
 * 2. 不允许 AppStorage 版本键；
 * 3. @StorageProp 只允许 SongEntryView 的 cloudAudioDownloadingIds 例外；
 * 4. 不允许 setCoverVersion / setCloudSyncStatusVersion 这类旁路 setter。
 *
 * 用法：node scripts/check-invalidation.mjs
 * 退出码：0 = 通过，1 = 有违规。
 */
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { join, relative } from 'node:path';

const ROOT = process.cwd();
const ETS_ROOT = join(ROOT, 'entry', 'src', 'main', 'ets');

const DOMAIN_VERSIONS = [
  'libraryVersion',
  'playlistVersion',
  'coverVersion',
  'languageVersion',
  'playlistCoverVersion'
];

const ALLOWED_BUMPS = [
  { file: 'viewmodel/PlayerViewModel.ets', method: 'bumpRevision' },
  { file: 'viewmodel/AppUiState.ets', method: 'bumpLanguage' },
  { file: 'viewmodel/LibraryViewState.ets', method: 'bumpPlaylistCover' }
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

/** 去掉 // 与 /* *\/ 注释，保留换行，避免注释里的示例被误报。 */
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

/** 从 methodName 的签名开始，找到方法体并替换为空白（保留换行）。 */
function stripMethodBody(source, methodName) {
  const signature = new RegExp(`\\b${methodName}\\s*\\(`);
  const match = signature.exec(source);
  if (!match) {
    return { source, found: false };
  }
  let i = match.index;
  let parenDepth = 0;
  let sawOpenParen = false;
  let bodyStart = -1;
  while (i < source.length) {
    const ch = source[i];
    if (ch === '(') {
      parenDepth++;
      sawOpenParen = true;
    } else if (ch === ')') {
      parenDepth--;
    } else if (ch === '{' && sawOpenParen && parenDepth === 0) {
      bodyStart = i;
      break;
    }
    i++;
  }
  if (bodyStart < 0) {
    return { source, found: false };
  }
  let depth = 0;
  let bodyEnd = bodyStart;
  for (let j = bodyStart; j < source.length; j++) {
    const ch = source[j];
    if (ch === '{') {
      depth++;
    } else if (ch === '}') {
      depth--;
      if (depth === 0) {
        bodyEnd = j;
        break;
      }
    }
  }
  const blank = source.slice(bodyStart, bodyEnd + 1).replace(/[^\n]/g, ' ');
  return { source: source.slice(0, bodyStart) + blank + source.slice(bodyEnd + 1), found: true };
}

function lineOf(source, index) {
  let line = 1;
  for (let i = 0; i < index && i < source.length; i++) {
    if (source[i] === '\n') {
      line++;
    }
  }
  return line;
}

const violations = [];
const files = walk(ETS_ROOT);

for (const full of files) {
  const rel = relative(ETS_ROOT, full).replaceAll('\\', '/');
  let source = stripComments(readFileSync(full, 'utf8'));

  const allowed = ALLOWED_BUMPS.filter((item) => rel.endsWith(item.file));
  for (const item of allowed) {
    const stripped = stripMethodBody(source, item.method);
    if (!stripped.found) {
      violations.push(`${rel}: allowed bump method ${item.method} not found`);
    }
    source = stripped.source;
  }

  const domainPattern = new RegExp(
    `\\b(${DOMAIN_VERSIONS.join('|')})\\s*(\\+\\+|\\+=|=(?![=>]))`,
    'g'
  );
  for (const match of source.matchAll(domainPattern)) {
    violations.push(`${rel}:${lineOf(source, match.index)}: direct write to ${match[1]}`);
  }

  for (const match of source.matchAll(/AppStorage[^\n]*Version/g)) {
    violations.push(`${rel}:${lineOf(source, match.index)}: AppStorage version key is forbidden`);
  }

  if (!rel.endsWith('pages/index/components/SongEntryView.ets')) {
    for (const match of source.matchAll(/@StorageProp\b/g)) {
      violations.push(`${rel}:${lineOf(source, match.index)}: @StorageProp is only allowed in SongEntryView.ets`);
    }
  }

  for (const match of source.matchAll(/\b(setCoverVersion|setCloudSyncStatusVersion)\b/g)) {
    violations.push(`${rel}:${lineOf(source, match.index)}: bypass setter ${match[1]} is forbidden`);
  }
}

if (violations.length > 0) {
  console.error(`Invalidation check failed: ${violations.length} violation(s)`);
  for (const item of violations) {
    console.error(`  - ${item}`);
  }
  process.exit(1);
}

console.log(`Invalidation check passed: ${files.length} file(s), 0 violation(s).`);
