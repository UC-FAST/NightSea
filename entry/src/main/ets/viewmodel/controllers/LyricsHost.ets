import { common } from '@kit.AbilityKit';
import { Song } from '../../model/Song';
import { LyricsLine } from '../../model/Lyrics';

/** 歌词云同步桥需要的最小宿主读写口；上下文类型可注入以便单测。 */
export interface LyricsCloudBridgeHost<TContext> {
  getSongs: () => Song[];
  getCurrentIndex: () => number;
  getContext: () => TContext | undefined;
  indexOfId: (songId: string) => number;
  setLyricsLoading: (loading: boolean) => void;
  setLyricsFailed: (failed: boolean) => void;
  setLyricsCleared: (cleared: boolean) => void;
  recomputeLyricsSourceSignature: () => void;
  markCloudLyricsApplied: (songId: string) => void;
  clearCloudLyricsApplied: (songId: string) => void;
  isCloudLyricsApplied: (songId: string) => boolean;
  showToast: (message: string, durationMs?: number) => void;
}

/** 歌词控制器需要宿主提供的观察状态读写口。 */
export interface LyricsHost extends LyricsCloudBridgeHost<common.UIAbilityContext> {
  getCurrentSong: () => Song | undefined;
  getPositionMs: () => number;
  getDurationMs: () => number;
  getLyricsLines: () => LyricsLine[];
  getCurrentLyricIndex: () => number;
  /** 翻译显示开关：桌面歌词/播控中心/卡片是否输出译文。 */
  isLyricsTranslationVisible: () => boolean;
  /** 罗马音显示开关：桌面歌词/播控中心/卡片是否输出罗马音。 */
  isLyricsRomajiVisible: () => boolean;
  setLyricsLines: (lines: LyricsLine[]) => void;
  setCurrentLyricIndex: (index: number) => void;
  setLyricsNoTimeline: (noTimeline: boolean) => void;
  setSaveAsPreparingLyrics: (value: boolean) => void;
}

/**
 * 歌词请求代际：主控制器与在线检索/云同步子模块共享同一实例，
 * 用于丢弃过期的异步结果（token）与判定是否有请求在途（loadingToken）。
 */
export class LyricsRequestSession {
  token: number = 0;
  loadingToken: number = -1;
}
