import { SongFileRow } from '../../model/SongFileRow';
import { SongMetaRow } from '../../model/SongMetaRow';
import { CoverFileRow } from '../../model/CoverFileRow';
import { isDeletedSongMeta } from '../../service/cloud/CloudSongTombstone';

/** 待确认上传日志解析结果：songKey 列表与对应云文件路径列表。 */
export class PendingUploadList {
  keys: string[] = [];
  paths: string[] = [];
}

/** 把新上传行追加到已有日志（每行 `songKey\tcloudPath`），去重并跳过空 songKey。 */
export function mergePendingUploadLines(existing: string, rows: SongFileRow[]): string[] {
  const lines: string[] = existing.length > 0 ? existing.split('\n') : [];
  for (let i = 0; i < rows.length; i++) {
    if (rows[i].songKey.length > 0) {
      const line: string = `${rows[i].songKey}\t${rows[i].cloudPath}`;
      if (lines.indexOf(line) < 0) {
        lines.push(line);
      }
    }
  }
  return lines;
}

/** 从非空日志中移除指定 songKey 的行，返回剩余日志文本。 */
export function dropPendingUploadKeys(existing: string, keys: string[]): string {
  const lines: string[] = existing.split('\n');
  const keep: string[] = [];
  for (let i = 0; i < lines.length; i++) {
    const parts: string[] = lines[i].split('\t');
    if (parts.length === 0 || keys.indexOf(parts[0]) < 0) {
      keep.push(lines[i]);
    }
  }
  return keep.join('\n');
}

/** 解析日志：取每行非空 songKey 及其非空云路径。 */
export function parsePendingUploads(raw: string): PendingUploadList {
  const result: PendingUploadList = new PendingUploadList();
  const lines: string[] = raw.split('\n');
  for (let i = 0; i < lines.length; i++) {
    const parts: string[] = lines[i].split('\t');
    if (parts.length > 0 && parts[0].length > 0) {
      result.keys.push(parts[0]);
      if (parts.length > 1 && parts[1].length > 0) {
        result.paths.push(parts[1]);
      }
    }
  }
  return result;
}

function songFileKeySet(rows: SongFileRow[]): Set<string> {
  const audioKeys: Set<string> = new Set<string>();
  for (let i = 0; i < rows.length; i++) {
    if (rows[i].songKey.length > 0) {
      audioKeys.add(rows[i].songKey);
    }
  }
  return audioKeys;
}

/** 待确认 key 中云端没有 songfiles 行的部分（保持原顺序）。 */
export function pendingKeysWithoutSongFiles(keys: string[], rows: SongFileRow[]): string[] {
  const audioKeys: Set<string> = songFileKeySet(rows);
  const orphanKeys: string[] = [];
  for (let i = 0; i < keys.length; i++) {
    if (!audioKeys.has(keys[i])) {
      orphanKeys.push(keys[i]);
    }
  }
  return orphanKeys;
}

/**
 * 历史孤儿：没有 songfiles 行的封面（墓碑 key 除外）与非墓碑 songmeta。
 * 先按封面行顺序、再按 meta 行顺序收集，去重。
 */
export function collectOrphanArtifactKeys(fileRows: SongFileRow[], metaRows: SongMetaRow[],
  coverRows: CoverFileRow[]): string[] {
  const audioKeys: Set<string> = songFileKeySet(fileRows);
  const orphanKeys: string[] = [];
  const seen: Set<string> = new Set<string>();
  const tombstoneKeys: Set<string> = new Set<string>();
  for (let i = 0; i < metaRows.length; i++) {
    if (isDeletedSongMeta(metaRows[i]) && metaRows[i].songKey.length > 0) {
      tombstoneKeys.add(metaRows[i].songKey);
    }
  }
  for (let i = 0; i < coverRows.length; i++) {
    const key: string = coverRows[i].songKey;
    if (key.length > 0 && !audioKeys.has(key) && !seen.has(key) && !tombstoneKeys.has(key)) {
      seen.add(key);
      orphanKeys.push(key);
    }
  }
  for (let i = 0; i < metaRows.length; i++) {
    if (isDeletedSongMeta(metaRows[i])) {
      continue;
    }
    const key: string = metaRows[i].songKey;
    if (key.length > 0 && !audioKeys.has(key) && !seen.has(key)) {
      seen.add(key);
      orphanKeys.push(key);
    }
  }
  return orphanKeys;
}
