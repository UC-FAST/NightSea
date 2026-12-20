import { LyricsSource } from './LyricsSource';

/** 歌词缓存、更新时间、清除/未命中标记与来源偏好；由 LibraryStorageService 暴露的领域访问对象实现。 */
export interface LyricsCacheAccess {
  loadLyrics(id: string): string;
  saveLyrics(id: string, content: string, sourceType?: string, sourceDetail?: string): boolean;
  /** 从云端歌词行恢复本地文件，并保留云端更新时间。 */
  saveLyricsFromCloud(id: string, content: string, sourceType?: string,
    sourceDetail?: string, updatedAt?: number): boolean;
  /** 本地歌词更新时间；旧索引回退文件 mtime。 */
  getLyricsUpdatedAt(id: string): number;
  touchLyricsUpdatedAt(id: string, updatedAt: number): void;
  getLyricsClearedAt(id: string): number;
  hasCachedLyrics(id: string): boolean;
  /** 删除单曲歌词文件、索引记录、「暂无歌词」标记与用户清除标记。 */
  deleteLyrics(id: string): void;
  /** 歌曲是否已有缓存歌词（不区分来源）。 */
  hasLyrics(id: string): boolean;
  /** 记录一次歌词搜索已完成但没有结果。 */
  markLyricsMissed(id: string): void;
  isLyricsMissed(id: string): boolean;
  /** 记录用户主动清除歌词；自动加载会跳过该歌曲，直到写入新歌词或显式重搜。 */
  markLyricsUserCleared(id: string): void;
  markLyricsUserClearedAt(id: string, at: number): void;
  clearLyricsUserCleared(id: string): void;
  isLyricsUserCleared(id: string): boolean;
  /** 读取歌词来源。 */
  getLyricsSource(id: string): LyricsSource;
  /** 读取单曲在线歌词来源偏好；未设置返回空串。 */
  getLyricsSourcePreference(songKey: string): string;
  /** 手动选择在线歌词源：记录偏好，下次播放该曲时优先使用。 */
  setLyricsSourcePreference(songKey: string, source: string): boolean;
  getLyricsCacheSize(): number;
  clearLyrics(): number;
}
