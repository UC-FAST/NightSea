/** 单文件夹同步的纯判定：扫描结果分类（刷新/移动候选）与提交阶段删除判定；不依赖平台 API。 */

import { Song } from '../../model/Song';

/** size/mtime 组合键：指纹不可用时用于改名/移动的唯一命中识别。 */
export function folderStatsKey(size: number, modifiedAt: number): string {
  return `${size}|${modifiedAt}`;
}

/** 同路径已有歌曲：扫描到的源文件有大小，且大小或修改时间与记录不同，才需要刷新。 */
export function shouldRefreshScannedFile(scannedSize: number, scannedModifiedAt: number,
  songSize: number, songModifiedAt: number): boolean {
  return scannedSize > 0 && (songSize !== scannedSize || songModifiedAt !== scannedModifiedAt);
}

/** 歌曲属于本文件夹、有路径键且本次扫描未见：可作为改名/移动候选。 */
export function isMissingFromFolderScan(songFolderKey: string, folderKey: string, sourceKey: string,
  scannedKeys: Set<string>): boolean {
  return songFolderKey === folderKey && sourceKey.length > 0 && !scannedKeys.has(sourceKey);
}

/** 记录了 size 或 mtime 的歌曲才能进入 size/mtime 移动候选。 */
export function hasFolderStats(size: number, modifiedAt: number): boolean {
  return size > 0 || modifiedAt > 0;
}

/**
 * 提交阶段删除判定：本文件夹内、扫描路径集合中没有、本轮未被移动认领，
 * 且不是批量同步的延迟删除模式。注意此处不要求路径键非空。
 */
export function shouldRemoveAfterFolderScan(songFolderKey: string, folderKey: string, songSourceKey: string,
  scannedKeys: Set<string>, movedThisRun: boolean, deferDeletion: boolean): boolean {
  return songFolderKey === folderKey && !scannedKeys.has(songSourceKey) && !movedThisRun && !deferDeletion;
}

/** 新增/删除/刷新/移动任一非零时需要提交曲库。 */
export function hasFolderLibraryChanges(added: number, removed: number, updated: number, moved: number): boolean {
  return added > 0 || removed > 0 || updated > 0 || moved > 0;
}

/**
 * 提交阶段把本轮新增歌曲并入提交列表（扫描期间不再逐首发布到曲库）。
 * 列表内已有同 id 记录时跳过，保持现有顺序、新增按导入顺序追加到末尾。
 */
export function appendFolderAddedSongs(nextSongs: Song[], added: Song[]): void {
  if (added.length === 0) {
    return;
  }
  const seenIds: Set<string> = new Set<string>();
  for (let i = 0; i < nextSongs.length; i++) {
    if (nextSongs[i].id.length > 0) {
      seenIds.add(nextSongs[i].id);
    }
  }
  for (let i = 0; i < added.length; i++) {
    const song: Song = added[i];
    if (song.id.length > 0) {
      if (seenIds.has(song.id)) {
        continue;
      }
      seenIds.add(song.id);
    }
    nextSongs.push(song);
  }
}
