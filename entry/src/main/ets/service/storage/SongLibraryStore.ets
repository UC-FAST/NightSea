import { Song } from '../../model/Song';
import { SongCoverPathUpdate, SongLoudnessUpdate, SongTrackNumberUpdate } from './SongRepository';

/** 歌曲库读写与单曲文件清理；由 LibraryStorageService 暴露的领域访问对象实现。 */
export interface SongLibraryStore {
  setSongsChangedListener(listener: (() => void) | undefined): void;
  didSongsLoadFail(): boolean;
  loadSongsFromPrefs(): Song[];
  saveSongsToPrefs(songs: Song[]): void;
  loadSongs(): Song[];
  saveSongs(songs: Song[]): void;
  /** 文件夹同步提交：增量异步写入新增/更新歌曲并删除缺失歌曲；返回是否成功（失败由调用方回退全量保存）。 */
  saveFolderDeltaAsync(added: Song[], updated: Song[], removedIds: string[]): Promise<boolean>;
  updateSongCoverPaths(updates: SongCoverPathUpdate[]): boolean;
  updateSongTrackNumbers(updates: SongTrackNumberUpdate[]): boolean;
  updateSongLoudness(id: string, gainDb: number, peak: number, ready: boolean, source: string): boolean;
  updateSongLoudnessBatch(updates: SongLoudnessUpdate[]): boolean;
  /** 沙箱文件是否仍存在，用于启动时检测被外部删除的音频。 */
  hasFile(path: string): boolean;
  /** 路径是否属于应用自己管理的音频副本（沙箱曲库、云端下载/旧云缓存）。 */
  isOwnedAudioPath(path: string): boolean;
  /** 删除歌曲对应的沙箱音频、封面、歌词与歌词索引；直连源文件绝不删除。 */
  deleteSong(song: Song, songsInUse?: Song[]): void;
}
