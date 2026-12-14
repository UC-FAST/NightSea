import { common } from '@kit.AbilityKit';
import { Song } from '../../model/Song';
import { LyricsLine } from '../../model/Lyrics';

/** 歌词控制器需要宿主提供的观察状态读写口。 */
export interface LyricsHost {
  getSongs: () => Song[];
  getCurrentIndex: () => number;
  getCurrentSong: () => Song | undefined;
  getPositionMs: () => number;
  getDurationMs: () => number;
  getContext: () => common.UIAbilityContext | undefined;
  getLyricsLines: () => LyricsLine[];
  getCurrentLyricIndex: () => number;
  indexOfId: (songId: string) => number;
  setLyricsLines: (lines: LyricsLine[]) => void;
  setCurrentLyricIndex: (index: number) => void;
  setLyricsLoading: (loading: boolean) => void;
  setLyricsFailed: (failed: boolean) => void;
  setLyricsNoTimeline: (noTimeline: boolean) => void;
  setLyricsCleared: (cleared: boolean) => void;
  setSaveAsPreparingLyrics: (value: boolean) => void;
  bumpLyricsSourceVersion: () => void;
  markCloudLyricsApplied: (songId: string) => void;
  clearCloudLyricsApplied: (songId: string) => void;
  isCloudLyricsApplied: (songId: string) => boolean;
  showToast: (message: string, durationMs?: number) => void;
}

/**
 * 歌词请求代际：主控制器与在线检索/云同步子模块共享同一实例，
 * 用于丢弃过期的异步结果（token）与判定是否有请求在途（loadingToken）。
 */
export class LyricsRequestSession {
  token: number = 0;
  loadingToken: number = -1;
}
