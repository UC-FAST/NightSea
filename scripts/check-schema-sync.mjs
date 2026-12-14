#!/usr/bin/env node
/**
 * 云表 schema 漂移检查。
 *
 * 对比：
 * - entry/src/main/ets/service/SchemaSql.ets 的 CREATE_*_SQL
 * - entry/src/main/resources/rawfile/arkdata/schema/sync_schema.json
 *
 * 第一版只比较表名与列集合，不比较类型/主键，避免误报。
 * 用法：node scripts/check-schema-sync.mjs
 * 退出码：0 = 一致，1 = 有差异或解析失败。
 */
import { readFileSync } from 'node:fs';
import { join } from 'node:path';

const ROOT = process.cwd();
const SQL_PATH = join(ROOT, 'entry', 'src', 'main', 'ets', 'service', 'SchemaSql.ets');
const JSON_PATH = join(ROOT, 'entry', 'src', 'main', 'resources', 'rawfile', 'arkdata', 'schema',
  'sync_schema.json');

const TABLES = [
  { name: 'playlists', constant: 'CREATE_PLAYLISTS_SQL' },
  { name: 'songmeta', constant: 'CREATE_SONG_META_SQL' },
  { name: 'songfiles', constant: 'CREATE_SONG_FILES_SQL' },
  { name: 'songcovers', constant: 'CREATE_SONG_COVERS_SQL' },
  { name: 'playlistmembers', constant: 'CREATE_PLAYLIST_MEMBERS_SQL' },
  { name: 'blockedstates', constant: 'CREATE_BLOCKED_STATES_SQL' },
  { name: 'songlyrics', constant: 'CREATE_SONG_LYRICS_SQL' },
  { name: 'nasconnections', constant: 'CREATE_NAS_CONNECTIONS_SQL' }
];

function readSqlConstant(source, name) {
  const pattern = new RegExp(`export\\s+const\\s+${name}\\s*:\\s*string\\s*=`);
  const match = pattern.exec(source);
  if (!match) {
    return undefined;
  }
  const start = match.index + match[0].length;
  let end = source.indexOf(';', start);
  if (end < 0) {
    end = source.length;
  }
  const body = source.slice(start, end);
  const literals = [...body.matchAll(/'([^']*)'/g)].map((item) => item[1]);
  return literals.length > 0 ? literals.join('') : undefined;
}

function parseCreateTable(sql, expectedTable) {
  const pattern = new RegExp(`CREATE\\s+TABLE\\s+IF\\s+NOT\\s+EXISTS\\s+${expectedTable}\\s*\\(([\\s\\S]*)\\)`, 'i');
  const match = pattern.exec(sql);
  if (!match) {
    return undefined;
  }
  const columns = [];
  for (const part of match[1].split(',')) {
    const trimmed = part.trim();
    if (trimmed.length === 0) {
      continue;
    }
    const first = trimmed.split(/\s+/)[0].replaceAll('"', '').replaceAll('`', '');
    if (first.length > 0) {
      columns.push(first);
    }
  }
  return columns;
}

function sameSet(a, b) {
  if (a.length !== b.length) {
    return false;
  }
  const sortedA = a.slice().sort();
  const sortedB = b.slice().sort();
  for (let i = 0; i < sortedA.length; i++) {
    if (sortedA[i] !== sortedB[i]) {
      return false;
    }
  }
  return true;
}

const sqlSource = readFileSync(SQL_PATH, 'utf8');
const schema = JSON.parse(readFileSync(JSON_PATH, 'utf8'));
const schemaTables = schema.dbSchema !== undefined && schema.dbSchema.length > 0
  ? schema.dbSchema[0].tables
  : [];
const failures = [];

for (const table of TABLES) {
  const sql = readSqlConstant(sqlSource, table.constant);
  if (sql === undefined) {
    failures.push(`${table.name}: constant ${table.constant} not found in SchemaSql.ets`);
    continue;
  }
  const sqlColumns = parseCreateTable(sql, table.name);
  if (sqlColumns === undefined) {
    failures.push(`${table.name}: CREATE TABLE not found in ${table.constant}`);
    continue;
  }
  const schemaTable = schemaTables.find((item) => item.tableName === table.name);
  if (schemaTable === undefined) {
    failures.push(`${table.name}: table not found in sync_schema.json`);
    continue;
  }
  const jsonColumns = (schemaTable.fields !== undefined ? schemaTable.fields : [])
    .map((field) => field.columnName);
  if (!sameSet(sqlColumns, jsonColumns)) {
    const missing = jsonColumns.filter((name) => sqlColumns.indexOf(name) < 0);
    const extra = sqlColumns.filter((name) => jsonColumns.indexOf(name) < 0);
    failures.push(`${table.name}: column mismatch; missing in SQL=[${missing.join(', ')}], ` +
      `extra in SQL=[${extra.join(', ')}]`);
  }
}

if (failures.length > 0) {
  console.error(`Schema sync check failed: ${failures.length} issue(s)`);
  for (const item of failures) {
    console.error(`  - ${item}`);
  }
  process.exit(1);
}

console.log(`Schema sync check passed: ${TABLES.length} table(s) aligned.`);
