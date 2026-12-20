import { common } from '@kit.AbilityKit';
import { LyricsLine } from '../../model/Lyrics';
import { Song } from '../../model/Song';
import { LyricsHost } from '../controllers/LyricsController';
import { LyricsUiSignalHost } from '../controllers/LyricsUiSignalController';

/** 歌词与歌词 UI 信号相关 Host 需要的最小宿主状态读写口。 */
export interface LyricsHostContext {
  getSongs: () => Song[];
  getCurrentIndex: () => number;
  currentSong: () => Song | undefined;
  getPositionMs: () => number;
  getDurationMs: () => number;
  getContext: () => common.UIAbilityContext | undefined;
  showToast: (message: string, durationMs?: number) => void;
  getLyricsLines: () => LyricsLine[];
  getCurrentLyricIndex: () => number;
  isLyricsTranslationVisible: () => boolean;
  isLyricsRomajiVisible: () => boolean;
  indexOfId: (songId: string) => number;
  setLyricsLines: (lines: LyricsLine[]) => void;
  setCurrentLyricIndex: (index: number) => void;
  setLyricsLoading: (loading: boolean) => void;
  setLyricsFailed: (failed: boolean) => void;
  setLyricsNoTimeline: (noTimeline: boolean) => void;
  setLyricsCleared: (cleared: boolean) => void;
  setSaveAsPreparingLyrics: (value: boolean) => void;
  recomputeLyricsSourceSignature: () => void;
  markCloudLyricsApplied: (songId: string) => void;
  clearCloudLyricsApplied: (songId: string) => void;
  isCloudLyricsApplied: (songId: string) => boolean;
  setExternalLyricsUri: (uri: string) => void;
  setExternalLyricsFileName: (fileName: string) => void;
  bumpExternalLyricsSeq: () => void;
  bumpLyricsRecenterSeq: () => void;
  bumpLyricsRebuildSeq: () => void;
}

export interface LyricsHosts {
  lyrics: LyricsHost;
  lyricsUiSignals: LyricsUiSignalHost;
}

function lyricsToast(ctx: LyricsHostContext, message: string, durationMs?: number): void {
  ctx.showToast(message, durationMs);
}

export function buildLyricsHosts(ctx: LyricsHostContext): LyricsHosts {
  const lyrics: LyricsHost = {
    getSongs: (): Song[] => ctx.getSongs(),
    getCurrentIndex: (): number => ctx.getCurrentIndex(),
    getCurrentSong: (): Song | undefined => ctx.currentSong(),
    getPositionMs: (): number => ctx.getPositionMs(),
    getDurationMs: (): number => ctx.getDurationMs(),
    getContext: () => ctx.getContext(),
    getLyricsLines: (): LyricsLine[] => ctx.getLyricsLines(),
    getCurrentLyricIndex: (): number => ctx.getCurrentLyricIndex(),
    isLyricsTranslationVisible: (): boolean => ctx.isLyricsTranslationVisible(),
    isLyricsRomajiVisible: (): boolean => ctx.isLyricsRomajiVisible(),
    indexOfId: (songId: string): number => ctx.indexOfId(songId),
    setLyricsLines: (lines: LyricsLine[]): void => ctx.setLyricsLines(lines),
    setCurrentLyricIndex: (index: number): void => ctx.setCurrentLyricIndex(index),
    setLyricsLoading: (loading: boolean): void => ctx.setLyricsLoading(loading),
    setLyricsFailed: (failed: boolean): void => ctx.setLyricsFailed(failed),
    setLyricsNoTimeline: (noTimeline: boolean): void => ctx.setLyricsNoTimeline(noTimeline),
    setLyricsCleared: (cleared: boolean): void => ctx.setLyricsCleared(cleared),
    setSaveAsPreparingLyrics: (value: boolean): void => ctx.setSaveAsPreparingLyrics(value),
    recomputeLyricsSourceSignature: (): void => ctx.recomputeLyricsSourceSignature(),
    markCloudLyricsApplied: (songId: string): void => ctx.markCloudLyricsApplied(songId),
    clearCloudLyricsApplied: (songId: string): void => ctx.clearCloudLyricsApplied(songId),
    isCloudLyricsApplied: (songId: string): boolean => ctx.isCloudLyricsApplied(songId),
    showToast: (message: string, durationMs?: number): void => lyricsToast(ctx, message, durationMs)
  };

  const lyricsUiSignals: LyricsUiSignalHost = {
    setExternalLyricsUri: (uri: string): void => ctx.setExternalLyricsUri(uri),
    setExternalLyricsFileName: (fileName: string): void => ctx.setExternalLyricsFileName(fileName),
    bumpExternalLyricsSeq: (): void => ctx.bumpExternalLyricsSeq(),
    bumpLyricsRecenterSeq: (): void => ctx.bumpLyricsRecenterSeq(),
    bumpLyricsRebuildSeq: (): void => ctx.bumpLyricsRebuildSeq()
  };

  const hosts: LyricsHosts = {
    lyrics: lyrics,
    lyricsUiSignals: lyricsUiSignals
  };
  return hosts;
}
