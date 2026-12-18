import { Song } from '../../model/Song';
import { estimateTimeline, findLineIndex, LyricsLine, parseLrc } from '../../model/Lyrics';
import { LyricsHost } from './LyricsHost';
import { buildStandardLrc, cardSecondaryLyricText, desktopLyricText, lyricTextAt, resolveTimelineDuration,
  romajiAt, translationAt } from './LyricsRules';

/** 歌词时间轴向播控中心/桌面歌词下发的端口。 */
export interface LyricsPlaybackOutput {
  setLyrics: (lyric: string, singleLine: string, nextLine?: string, translation?: string,
    romaji?: string, desktopText?: string) => void;
  updateLyricLine: (singleLine: string, nextLine?: string, translation?: string, romaji?: string,
    desktopText?: string) => void;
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
      this.audio.updateLyricLine(this.currentLyricText(), this.nextLyricText(), this.currentTranslation(),
        this.currentRomaji(), this.currentDesktopText());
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
    this.audio.updateLyricLine(this.currentLyricText(), this.nextLyricText(), this.currentTranslation(),
      this.currentRomaji(), this.currentDesktopText());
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
    this.lyricsRaw = buildStandardLrc(estimated, this.translationVisible(), this.romajiVisible());
    this.audio.setLyrics(this.lyricsRaw, this.currentLyricText(), this.nextLyricText(),
      this.currentTranslation(), this.currentRomaji(), this.currentDesktopText());
  }

  /** 翻译/罗马音显示开关变化后：按最新开关重建标准 LRC 并刷新播控中心/桌面歌词/卡片。 */
  refreshDisplay(): void {
    const lines: LyricsLine[] = this.currentLines();
    if (lines.length === 0) {
      return;
    }
    this.lyricsRaw = buildStandardLrc(lines, this.translationVisible(), this.romajiVisible());
    this.audio.setLyrics(this.lyricsRaw, this.currentLyricText(), this.nextLyricText(),
      this.currentTranslation(), this.currentRomaji(), this.currentDesktopText());
  }

  currentLyricText(): string {
    return lyricTextAt(this.currentLines(), this.host.getCurrentLyricIndex());
  }

  /** 当前行译文；翻译显示关闭或无译文时为空串。 */
  private currentTranslation(): string {
    return translationAt(this.currentLines(), this.host.getCurrentLyricIndex(), this.translationVisible());
  }

  /** 当前行罗马音；罗马音显示关闭或无罗马音时为空串。 */
  private currentRomaji(): string {
    return romajiAt(this.currentLines(), this.host.getCurrentLyricIndex(), this.romajiVisible());
  }

  /**
   * 卡片第二行文本：优先当前行译文（开启且有），其次罗马音（开启且有），
   * 否则仍是当前行之后第一条非空且不重复的歌词。
   */
  private nextLyricText(): string {
    return cardSecondaryLyricText(this.currentLines(), this.host.getCurrentLyricIndex(),
      this.translationVisible(), this.romajiVisible());
  }

  /** 桌面歌词文本：按翻译/罗马音开关组合合成（含下一句预览）。 */
  private currentDesktopText(): string {
    return desktopLyricText(this.currentLines(), this.host.getCurrentLyricIndex(),
      this.translationVisible(), this.romajiVisible());
  }

  private translationVisible(): boolean {
    return this.host.isLyricsTranslationVisible();
  }

  private romajiVisible(): boolean {
    return this.host.isLyricsRomajiVisible();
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
    this.lyricsRaw = buildStandardLrc(lines, this.translationVisible(), this.romajiVisible());
    this.audio.setLyrics(this.lyricsRaw, this.currentLyricText(), this.nextLyricText(),
      this.currentTranslation(), this.currentRomaji(), this.currentDesktopText());
  }
}
