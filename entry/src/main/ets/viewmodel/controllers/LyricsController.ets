import { common } from '@kit.AbilityKit';
import { picker } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { MS_PER_SECOND, SECONDS_PER_MINUTE } from '../../common/Constants';
import { Logger } from '../../common/Logger';
import { I18n } from '../../common/I18n';
import { SongKey } from '../../common/SongKey';
import { TOAST_DEFAULT_MS } from '../../common/Timing';
import { Song } from '../../model/Song';
import { estimateTimeline, findLineIndex, hasTimedLyrics, LyricsLine, parseLrc, readLrcOffset,
  writeLrcOffset } from '../../model/Lyrics';
import { AudioService } from '../../service/AudioService';
import { CacheService, LyricsSource } from '../../service/CacheService';
import { LyricsResult, LyricsService } from '../../service/LyricsService';
import { MusicFolderService } from '../../service/MusicFolderService';

/** 歌词控制器需要宿主提供的观察状态读写口。 */
export interface LyricsHost {
  getSongs: () => Song[];
  getCurrentIndex: () => number;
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
  showToast: (message: string, durationMs?: number) => void;
}

/**
 * 歌词缓存/联网检索/解析/播控中心同步。
 * 歌词观察状态仍由 PlayerViewModel 持有，本控制器只负责行为与请求代际。
 */
export class LyricsController {
  private cache: CacheService;
  private service: LyricsService;
  private audio: AudioService;
  private host: LyricsHost;
  private lyricsToken: number = 0;
  private lyricsLoadingToken: number = -1;
  private lyricsRaw: string = '';

  constructor(cache: CacheService, service: LyricsService, audio: AudioService, host: LyricsHost) {
    this.cache = cache;
    this.service = service;
    this.audio = audio;
    this.host = host;
  }

  refreshLyrics(): void {
    const songs: Song[] = this.host.getSongs();
    const index: number = this.host.getCurrentIndex();
    if (index < 0 || index >= songs.length) {
      return;
    }
    this.loadLyrics(songs[index], true);
  }

  /** 手动指定在线歌词源检索；命中后写入缓存并更新当前歌曲。 */
  async searchLyricsFromSource(songId: string, source: string): Promise<boolean> {
    const index: number = this.host.indexOfId(songId);
    if (index < 0) {
      return false;
    }
    const song: Song = this.host.getSongs()[index];
    const isCurrent: boolean = this.host.getCurrentIndex() === index;
    let token: number = -1;
    if (isCurrent) {
      token = ++this.lyricsToken;
      this.lyricsLoadingToken = token;
      this.host.setLyricsCleared(false);
      this.host.setLyricsLoading(true);
      this.host.setLyricsFailed(false);
    }
    const result: LyricsResult = await this.service.searchSource(source, song.title, song.artist, song.durationMs);
    if (isCurrent) {
      if (token !== this.lyricsToken) {
        return false;
      }
      this.host.setLyricsLoading(false);
      this.lyricsLoadingToken = -1;
    }
    if (result.cancelled) {
      return false;
    }
    if (result.content.length === 0) {
      if (isCurrent) {
        this.host.setLyricsFailed(result.networkFailed);
      }
      this.host.showToast(I18n.t(result.networkFailed ? 'lyrics_search_failed' : 'no_lyrics'), TOAST_DEFAULT_MS);
      return false;
    }
    this.cache.setLyricsSourcePreference(SongKey.of(song), result.source);
    if (this.cache.saveLyrics(song.id, result.content, 'api', result.source)) {
      this.host.bumpLyricsSourceVersion();
    }
    if (isCurrent) {
      this.applyLyrics(result.content, song);
      this.host.setLyricsCleared(false);
      this.host.setLyricsFailed(false);
      this.host.setLyricsLoading(false);
      this.host.bumpLyricsSourceVersion();
    }
    this.host.showToast(I18n.t('lyrics_applied_online'), TOAST_DEFAULT_MS);
    return true;
  }

  /** 清除指定歌曲的歌词缓存；正在播放时同步清空歌词页。 */
  clearLyricsForSong(songId: string): void {
    this.cache.deleteLyrics(songId);
    // 先删缓存再打标：deleteForSong 会清掉旧清除态。
    this.cache.markLyricsUserCleared(songId);
    this.host.bumpLyricsSourceVersion();
    const index: number = this.host.indexOfId(songId);
    if (index >= 0 && index === this.host.getCurrentIndex()) {
      this.lyricsToken++;
      this.lyricsLoadingToken = -1;
      this.lyricsRaw = '';
      this.host.setLyricsCleared(true);
      this.host.setLyricsLines([]);
      this.host.setCurrentLyricIndex(-1);
      this.host.setLyricsLoading(false);
      this.host.setLyricsFailed(false);
      this.host.setLyricsNoTimeline(false);
      this.audio.setLyrics('', '');
    }
    this.host.showToast(I18n.t('lyrics_cleared'), TOAST_DEFAULT_MS);
  }

  /** 读取指定歌曲缓存歌词的文件级偏移；无歌词返回 0。 */
  readLyricsOffset(songId: string): number {
    const content: string = this.cache.loadLyrics(songId);
    return content.length > 0 ? readLrcOffset(content) : 0;
  }

  /** 偏移只对带时间码的歌词有意义。 */
  isLyricsOffsetAvailable(songId: string): boolean {
    const content: string = this.cache.loadLyrics(songId);
    return content.length > 0 && hasTimedLyrics(content);
  }

  /**
   * 把新的偏移写入缓存歌词文件并立即重载当前曲。
   * 写入前统一清理旧 [offset] 标签，避免重复叠加。
   */
  setLyricsOffset(songId: string, offsetMs: number): boolean {
    const index: number = this.host.indexOfId(songId);
    if (index < 0) {
      return false;
    }
    const content: string = this.cache.loadLyrics(songId);
    if (content.length === 0 || !hasTimedLyrics(content)) {
      this.host.showToast(I18n.t('lyrics_offset_unavailable'), TOAST_DEFAULT_MS);
      return false;
    }
    const updated: string = writeLrcOffset(content, offsetMs);
    const source: LyricsSource = this.cache.getLyricsSource(songId);
    if (!this.cache.saveLyrics(songId, updated, source.type, source.detail)) {
      this.host.showToast(I18n.t('lyrics_offset_write_failed'), TOAST_DEFAULT_MS);
      return false;
    }
    if (this.host.getCurrentIndex() === index) {
      this.loadLyricsFromCache(this.host.getSongs()[index]);
    }
    return true;
  }

  /** 手动选择本地 .lrc，覆盖该歌曲当前歌词并记录来源路径。 */
  async pickLocalLyrics(songId: string): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      return;
    }
    const index: number = this.host.indexOfId(songId);
    if (index < 0) {
      return;
    }
    const song: Song = this.host.getSongs()[index];
    try {
      const documentPicker = new picker.DocumentViewPicker(context);
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      options.fileSuffixFilters = [`${I18n.t('lyrics_file_filter')}|.lrc`];
      const uris: string[] = await documentPicker.select(options);
      if (uris.length === 0) {
        return;
      }
      const uri: string = uris[0];
      const key: string = MusicFolderService.dedupKey(uri).toLowerCase();
      if (!key.endsWith('.lrc')) {
        this.host.showToast(I18n.t('choose_lrc'), TOAST_DEFAULT_MS);
        return;
      }
      if (!this.cache.importLyricsFromUri(uri, song.id)) {
        this.host.showToast(I18n.t('lyrics_read_failed'), TOAST_DEFAULT_MS);
        return;
      }
      this.host.bumpLyricsSourceVersion();
      const currentIndex: number = this.host.getCurrentIndex();
      const songs: Song[] = this.host.getSongs();
      if (currentIndex >= 0 && currentIndex < songs.length && songs[currentIndex].id === song.id) {
        this.loadLyricsFromCache(song);
      }
      this.host.showToast(I18n.t('lyrics_applied'), TOAST_DEFAULT_MS);
    } catch (err) {
      Logger.warn('Lyrics', `pick local lyrics failed: ${(err as BusinessError).message}`);
      this.host.showToast(I18n.t('lyrics_select_failed'), TOAST_DEFAULT_MS);
    }
  }

  /** 仅从本地缓存恢复歌词，不发起网络请求；用于启动时恢复上次歌曲。 */
  loadLyricsFromCache(song: Song): void {
    this.lyricsToken++;
    this.lyricsLoadingToken = -1;
    this.lyricsRaw = '';
    this.host.setLyricsCleared(false);
    this.host.setLyricsLines([]);
    this.host.setCurrentLyricIndex(-1);
    this.host.setLyricsFailed(false);
    this.host.setLyricsNoTimeline(false);
    this.host.setLyricsLoading(false);
    this.audio.setLyrics('', '');
    const cached: string = this.cache.loadLyrics(song.id);
    if (cached.length > 0) {
      this.applyLyrics(cached, song);
    } else if (this.cache.isLyricsUserCleared(song.id)) {
      this.host.setLyricsCleared(true);
    }
  }

  async loadLyrics(song: Song, force: boolean): Promise<void> {
    const token: number = ++this.lyricsToken;
    this.lyricsLoadingToken = -1;
    this.lyricsRaw = '';
    this.host.setLyricsCleared(false);
    this.host.setLyricsLines([]);
    this.host.setCurrentLyricIndex(-1);
    this.host.setLyricsFailed(false);
    this.host.setLyricsNoTimeline(false);
    this.host.setLyricsLoading(false);
    this.audio.setLyrics('', '');

    const cached: string = this.cache.loadLyrics(song.id);
    if (!force) {
      if (cached.length > 0) {
        this.applyLyrics(cached, song);
        return;
      }
      if (this.cache.isLyricsUserCleared(song.id)) {
        this.host.setLyricsCleared(true);
        Logger.info('Lyrics', `${song.title}: skip auto search (user cleared)`);
        return;
      }
      if (this.cache.isLyricsMissed(song.id)) {
        // 已知无歌词：不再每次播放都发起三源检索；显式重搜/选源仍可强制检索。
        Logger.info('Lyrics', `${song.title}: skip auto search (missed)`);
        return;
      }
    }

    this.host.setLyricsLoading(true);
    this.lyricsLoadingToken = token;
    let result: LyricsResult = new LyricsResult('', false);
    try {
      result = await this.searchLyricsForSong(song);
    } catch (err) {
      result = new LyricsResult('', true);
      Logger.warn('Lyrics', `search failed: ${(err as BusinessError).message}`);
    } finally {
      if (this.lyricsLoadingToken === token) {
        this.host.setLyricsLoading(false);
        this.lyricsLoadingToken = -1;
      }
    }
    if (token !== this.lyricsToken || result.cancelled) {
      return;
    }
    if (result.content.length === 0) {
      this.host.setLyricsFailed(result.networkFailed);
      this.audio.setLyrics('', '');
      if (!result.networkFailed) {
        this.cache.markLyricsMissed(song.id);
      }
      this.host.bumpLyricsSourceVersion();
      Logger.info('Lyrics', `${song.title}: miss, networkFailed=${result.networkFailed}`);
      return;
    }
    Logger.info('Lyrics', `${song.title}: hit from ${result.source.length > 0 ? result.source : 'unknown'}`);
    if (this.cache.saveLyrics(song.id, result.content, 'api', result.source)) {
      this.host.bumpLyricsSourceVersion();
    }
    this.applyLyrics(result.content, song);
  }

  /** 另存为前确保有歌词；本地无缓存时在线拉取。用户已清除时不回填。 */
  async ensureLyricsForSave(song: Song): Promise<string> {
    const cached: string = this.cache.loadLyrics(song.id);
    if (cached.length > 0) {
      return cached;
    }
    if (this.cache.isLyricsUserCleared(song.id)) {
      return '';
    }
    this.host.setSaveAsPreparingLyrics(true);
    try {
      const result: LyricsResult = await this.searchLyricsForSong(song);
      if (result.cancelled || result.content.length === 0) {
        return '';
      }
      Logger.info('Save', `fetched lyrics before save: ${song.title}`);
      if (this.cache.saveLyrics(song.id, result.content, 'api', result.source)) {
        this.host.bumpLyricsSourceVersion();
      }
      const songs: Song[] = this.host.getSongs();
      const currentIndex: number = this.host.getCurrentIndex();
      if (currentIndex >= 0 && currentIndex < songs.length && songs[currentIndex].id === song.id) {
        this.applyLyrics(result.content, song);
      }
      return result.content;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Save', `fetch lyrics before save failed: ${err.code} ${err.message}`);
      return '';
    } finally {
      this.host.setSaveAsPreparingLyrics(false);
    }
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
      this.audio.updateLyricLine(this.currentLyricText());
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
    this.audio.updateLyricLine(this.currentLyricText());
  }

  /** 时长就绪后为无时间轴歌词补估算时间。 */
  retimeForDuration(durationMs: number): void {
    const lines: LyricsLine[] = this.currentLines();
    if (lines.length === 0) {
      return;
    }
    const estimated: LyricsLine[] = estimateTimeline(lines, durationMs);
    this.host.setLyricsLines(estimated.slice());
  }

  /** 清空当前歌词与请求代际；clearAudio 为 true 时同时清空播控中心歌词。 */
  resetState(clearAudio: boolean): void {
    this.lyricsToken++;
    this.lyricsLoadingToken = -1;
    this.lyricsRaw = '';
    this.host.setLyricsLines([]);
    this.host.setCurrentLyricIndex(-1);
    this.host.setLyricsLoading(false);
    this.host.setLyricsFailed(false);
    this.host.setLyricsNoTimeline(false);
    if (clearAudio) {
      this.audio.setLyrics('', '');
    }
  }

  /** 清缓存专用：先中止在途请求，再清空状态并推进来源版本。 */
  resetForCacheClear(): void {
    this.service.cancel();
    this.lyricsToken++;
    this.lyricsLoadingToken = -1;
    this.lyricsRaw = '';
    this.host.setLyricsLines([]);
    this.host.setCurrentLyricIndex(-1);
    this.host.setLyricsLoading(false);
    this.host.setLyricsFailed(false);
    this.host.setLyricsNoTimeline(false);
    this.audio.setLyrics('', '');
    this.host.bumpLyricsSourceVersion();
  }

  bumpSourceVersion(): void {
    this.host.bumpLyricsSourceVersion();
  }

  currentLyricText(): string {
    const index: number = this.host.getCurrentLyricIndex();
    const lines: LyricsLine[] = this.currentLines();
    if (index >= 0 && index < lines.length) {
      return lines[index].text;
    }
    return '';
  }

  private currentLines(): LyricsLine[] {
    return this.host.getLyricsLines();
  }

  /** 拉取歌词：有手动来源偏好时先试偏好源，未命中再回退多源搜索。 */
  private async searchLyricsForSong(song: Song): Promise<LyricsResult> {
    const songKey: string = SongKey.of(song);
    const preferred: string = this.cache.getLyricsSourcePreference(songKey);
    if (preferred.length === 0) {
      return this.service.search(song.title, song.artist, song.durationMs);
    }
    const manual: LyricsResult =
      await this.service.searchSource(preferred, song.title, song.artist, song.durationMs);
    if (manual.cancelled || manual.content.length > 0) {
      return manual;
    }
    return this.service.search(song.title, song.artist, song.durationMs);
  }

  private applyLyrics(content: string, song: Song): void {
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
      const duration: number = this.host.getDurationMs() > 0 ? this.host.getDurationMs() : song.durationMs;
      lines = estimateTimeline(lines, duration);
    }
    this.host.setLyricsLines(lines);
    this.host.setLyricsCleared(false);
    this.host.setLyricsFailed(false);
    this.host.setCurrentLyricIndex(findLineIndex(lines, this.host.getPositionMs()));
    this.lyricsRaw = this.buildStandardLrc(lines);
    this.audio.setLyrics(this.lyricsRaw, this.currentLyricText());
  }

  private pad2(value: number): string {
    return value < 10 ? `0${value}` : `${value}`;
  }

  /** 播控中心要求标准 LRC：两位毫秒/厘秒时间戳 + \r\n 换行。 */
  private buildStandardLrc(lines: LyricsLine[]): string {
    let out: string = '';
    for (let i = 0; i < lines.length; i++) {
      const startMs: number = Math.max(0, lines[i].startTime);
      const totalSec: number = Math.floor(startMs / MS_PER_SECOND);
      const minute: number = Math.floor(totalSec / SECONDS_PER_MINUTE);
      const second: number = totalSec % SECONDS_PER_MINUTE;
      const centi: number = Math.floor((startMs % MS_PER_SECOND) / 10);
      out += `[${this.pad2(minute)}:${this.pad2(second)}.${this.pad2(centi)}]${lines[i].text}\r\n`;
    }
    return out;
  }
}
