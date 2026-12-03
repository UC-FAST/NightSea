import { SongLyricRow } from '../model/SongLyricRow';

/** 云端歌词行与本地缓存比较后的动作。 */
export enum CloudLyricAction {
  NONE = 0,
  APPLY_CONTENT = 1,
  APPLY_CLEARED = 2,
  RELEASE_CLEARED = 3
}

/**
 * 决定云端歌词行是否覆盖本地。
 * - allowCreate=false：同步后合并，只更新已有本地歌词，不批量新建文件。
 * - allowCreate=true：播放/另存为时的按需拉取，没有本地文件也允许创建。
 */
export function cloudLyricAction(row: SongLyricRow, hasLocal: boolean,
  localUpdatedAt: number, clearedAt: number, allowCreate: boolean): CloudLyricAction {
  if (row.songKey.length === 0) {
    return CloudLyricAction.NONE;
  }
  if (row.cleared) {
    if (!hasLocal) {
      return row.updatedAt >= clearedAt ? CloudLyricAction.APPLY_CLEARED : CloudLyricAction.NONE;
    }
    return row.updatedAt > localUpdatedAt ? CloudLyricAction.APPLY_CLEARED : CloudLyricAction.NONE;
  }
  if (row.content.length === 0) {
    return CloudLyricAction.NONE;
  }
  if (!hasLocal) {
    if (row.updatedAt <= clearedAt) {
      return CloudLyricAction.NONE;
    }
    return allowCreate ? CloudLyricAction.APPLY_CONTENT : CloudLyricAction.RELEASE_CLEARED;
  }
  return row.updatedAt > localUpdatedAt ? CloudLyricAction.APPLY_CONTENT : CloudLyricAction.NONE;
}

/**
 * 当前歌词来源为云同步时：云端正文是否应直接覆盖当前歌词。
 * 只看正文是否不同，不看 updatedAt；墓碑/空正文由既有时间戳逻辑处理。
 */
export function shouldAdoptCloudContent(row: SongLyricRow | undefined,
  localContent: string): boolean {
  if (row === undefined || row.cleared || row.content.length === 0) {
    return false;
  }
  return row.content !== localContent;
}
