import { Song } from '../../model/Song';
import { estimateTimeline, findLineIndex, LyricsLine, parseLrc } from '../../model/Lyrics';
import { LyricsHost } from './LyricsHost';
import { buildStandardLrc, lyricTextAt, nextDistinctLyricText, resolveTimelineDuration } from './LyricsRules';

/** 歌词时间轴向播控中心/桌面歌词下发的端口。 */
export interface LyricsPlaybackOutput {
  setLyrics: (lyric: string, singleLine: string, nextLine?: string) => void;
  updateLyricLine: (singleLine: string, nextLine?: string) => void;
}

/**
 * 歌词解析/时间轴/播控输出：把歌词正文写入宿主观察状态，并同步播控中心与桌面歌词。
 * 观察状态仍由宿主持有，本类只保存最近一次下发的标准 LRC。
 */
export class LyricsTimelinePresenter {
  private audio: LyricsPlaybackOutput;
  private host: LyricsHost;
  private lyricsRaw: string = '';

  constructor(audio: LyricsPlaybackOutput, host: LyricsHost) {
    this.audio = audio;
    this.host = host;
  }

  /** 清掉已下发的标准 LRC 记录（不触碰播控中心）。 */
  clearRaw(): void {
    this.lyricsRaw = '';
  }

  /** 清空播控中心/桌面歌词。 */
  clearAudio(): void {
    this.audio.setLyrics('', '');
  }

  /** 播放进度推进时同步当前歌词行；无歌词时无操作。 */
  syncLineIndex(positionMs: number): void {
    const lines: LyricsLine[] = this.currentLines();
    if (lines.length === 0) {
      return;
    }
    // 传入当前行作为优先项：同一时间戳多行时保持点击选中的行，不被拉到组末行
    const index: number = findLineIndex(lines, positionMs, this.host.getCurrentLyricIndex());
    if (index !== this.host.getCurrentLyricIndex()) {
      this.host.setCurrentLyricIndex(index);
      this.audio.updateLyricLine(this.currentLyricText(), this.nextLyricText());
    }
  }

  /** 点击歌词行后把高亮锁定到该行；同一时间戳多行时不再被二分查找拉到组末行。 */
  selectLine(index: number): void {
    const lines: LyricsLine[] = this.currentLines();
    if (index < 0 || index >= lines.length) {
      return;
    }
    if (this.host.getCurrentLyricIndex() === index) {
      return;
    }
    this.host.setCurrentLyricIndex(index);
    this.audio.updateLyricLine(this.currentLyricText(), this.nextLyricText());
  }

  /** 时长就绪后为无时间轴歌词补估算时间，并同步播控中心/桌面歌词。 */
  retimeForDuration(durationMs: number): void {
    const lines: LyricsLine[] = this.currentLines();
    if (lines.length === 0) {
      return;
    }
    const estimated: LyricsLine[] = estimateTimeline(lines, durationMs);
    this.host.setLyricsLines(estimated.slice());
    this.host.setCurrentLyricIndex(findLineIndex(estimated, this.host.getPositionMs()));
    this.lyricsRaw = buildStandardLrc(estimated);
    this.audio.setLyrics(this.lyricsRaw, this.currentLyricText(), this.nextLyricText());
  }

  currentLyricText(): string {
    return lyricTextAt(this.currentLines(), this.host.getCurrentLyricIndex());
  }

  /** 当前行之后第一条非空且不重复的歌词，用于卡片第二行预览。 */
  private nextLyricText(): string {
    return nextDistinctLyricText(this.currentLines(), this.host.getCurrentLyricIndex());
  }

  private currentLines(): LyricsLine[] {
    return this.host.getLyricsLines();
  }

  applyLyrics(content: string, song: Song): void {
    const parsed = parseLrc(content);
    if (parsed.lines.length === 0) {
      this.host.setLyricsLines([]);
      this.host.setCurrentLyricIndex(-1);
      this.host.setLyricsNoTimeline(false);
      this.audio.setLyrics('', '');
      return;
    }
    let lines: LyricsLine[] = parsed.lines;
    this.host.setLyricsNoTimeline(!parsed.hasTimeline);
    if (!parsed.hasTimeline) {
      const duration: number = resolveTimelineDuration(this.host.getDurationMs(), song.durationMs);
      lines = estimateTimeline(lines, duration);
    }
    this.host.setLyricsLines(lines);
    this.host.setLyricsCleared(false);
    this.host.setLyricsFailed(false);
    this.host.setCurrentLyricIndex(findLineIndex(lines, this.host.getPositionMs()));
    this.lyricsRaw = buildStandardLrc(lines);
    this.audio.setLyrics(this.lyricsRaw, this.currentLyricText(), this.nextLyricText());
  }
}
