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
import { AccountService } from '../../service/AccountService';
import { CacheService, LyricsSource } from '../../service/CacheService';
import { cloudSyncService } from '../../service/CloudSyncService';
import { TABLE_SONG_LYRICS } from '../../service/cloud/CloudTableDefinitions';
import { LyricsResult, LyricsService } from '../../service/LyricsService';
import { lyricsCloudSyncService } from '../../service/LyricsCloudSyncService';
import { MusicFolderService } from '../../service/MusicFolderService';
import { OnlineLyricsMemory } from './OnlineLyricsMemory';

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
  /** 首次歌词云同步后做一次本地回填；失败时下次同步重试。 */
  private cloudReconciled: boolean = false;
  private cloudMergePromise: Promise<void> | undefined = undefined;
  /** 云不可用时的自动补拉节流，避免重复查询同一首歌。 */
  private lastLyricsAutoLoadSongId: string = '';
  private lastLyricsAutoLoadAt: number = 0;
  /** 同曲自动加载在途标记：云端查询阶段也要避免重复进入。 */
  private autoLoadInFlightSongId: string = '';
  /** 在线歌词仅会话内缓存；不写歌词文件或云端。 */
  private onlineLyrics: OnlineLyricsMemory = new OnlineLyricsMemory();

  constructor(cache: CacheService, service: LyricsService, audio: AudioService, host: LyricsHost) {
    this.cache = cache;
    this.service = service;
    this.audio = audio;
    this.host = host;
  }

  private currentSong(): Song | undefined {
    const current: Song | undefined = this.host.getCurrentSong();
    if (current !== undefined) {
      return current;
    }
    const songs: Song[] = this.host.getSongs();
    const index: number = this.host.getCurrentIndex();
    return index >= 0 && index < songs.length ? songs[index] : undefined;
  }

  private cachedLyrics(song: Song): string {
    return song.onlineOnly ? this.onlineLyrics.get(song.id) : this.cache.loadLyrics(song.id);
  }

  private hasLyrics(song: Song): boolean {
    return song.onlineOnly ? this.onlineLyrics.has(song.id) : this.cache.hasLyrics(song.id);
  }

  private rememberLyrics(song: Song, content: string, sourceType: string = '',
    sourceDetail: string = ''): boolean {
    if (song.onlineOnly) {
      this.onlineLyrics.remember(song.id, content, sourceDetail);
      return this.onlineLyrics.has(song.id);
    }
    return this.cache.saveLyrics(song.id, content, sourceType, sourceDetail);
  }

  private isLyricsMissed(song: Song): boolean {
    return song.onlineOnly ? this.onlineLyrics.isMiss(song.id) : this.cache.isLyricsMissed(song.id);
  }

  private markLyricsMissed(song: Song): void {
    if (song.onlineOnly) {
      this.onlineLyrics.markMiss(song.id);
      return;
    }
    this.cache.markLyricsMissed(song.id);
  }

  private isLyricsUserCleared(song: Song): boolean {
    return song.onlineOnly ? false : this.cache.isLyricsUserCleared(song.id);
  }

  refreshLyrics(): void {
    const song: Song | undefined = this.currentSong();
    if (song === undefined) {
      return;
    }
    this.onlineLyrics.clearMiss(song.id);
    this.loadLyrics(song, true);
  }

  /** NAS 元数据晚到时清除该在线歌曲的会话内 miss，允许使用新标题重新检索。 */
  clearOnlineLyricsMiss(songId: string): void {
    this.onlineLyrics.clearMiss(songId);
  }

  onlineLyricsSource(songId: string): string {
    return this.onlineLyrics.getSource(songId);
  }

  /** 当前歌曲歌词内容：在线读会话内存，本地读歌词缓存。 */
  lyricsContent(songId: string): string {
    const current: Song | undefined = this.currentSong();
    if (current !== undefined && current.onlineOnly && current.id === songId) {
      return this.onlineLyrics.get(songId);
    }
    return this.cache.loadLyrics(songId);
  }

  /** 手动指定在线歌词源检索；命中后写入缓存并更新当前歌曲。 */
  async searchLyricsFromSource(songId: string, source: string): Promise<boolean> {
    const online: Song | undefined = this.host.getCurrentSong();
    if (online !== undefined && online.onlineOnly && online.id === songId) {
      return await this.searchOnlineLyricsSource(online, source);
    }
    const index: number = this.host.indexOfId(songId);
    if (index < 0) {
      return false;
    }
    if (source === 'cloud') {
      return this.pullCloudLyrics(songId);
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
    let result: LyricsResult = new LyricsResult('', true);
    try {
      result = await this.service.searchSource(source, song.title, song.artist, song.durationMs);
    } catch (err) {
      Logger.warn('Lyrics', `search source failed: ${(err as BusinessError).message}`);
      if (isCurrent && token === this.lyricsToken) {
        this.host.setLyricsLoading(false);
        this.lyricsLoadingToken = -1;
        this.host.setLyricsFailed(true);
      }
      this.host.showToast(I18n.t('lyrics_search_failed'), TOAST_DEFAULT_MS);
      return false;
    }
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
      this.host.clearCloudLyricsApplied(song.id);
      this.host.bumpLyricsSourceVersion();
      this.saveLyricsToCloud(song, result.content, 'api', result.source);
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

  /** 在线歌曲按指定来源换歌词；结果只写会话内缓存。 */
  private async searchOnlineLyricsSource(song: Song, source: string): Promise<boolean> {
    if (source === 'cloud') {
      return false;
    }
    const token: number = ++this.lyricsToken;
    this.lyricsLoadingToken = token;
    this.host.setLyricsCleared(false);
    this.host.setLyricsLoading(true);
    this.host.setLyricsFailed(false);
    let result: LyricsResult = new LyricsResult('', true);
    try {
      result = await this.service.searchSource(source, song.title, song.artist, song.durationMs);
    } catch (err) {
      Logger.warn('Lyrics', `online source search failed: ${(err as BusinessError).message}`);
      if (token === this.lyricsToken) {
        this.host.setLyricsLoading(false);
        this.lyricsLoadingToken = -1;
        this.host.setLyricsFailed(true);
        this.host.showToast(I18n.t('lyrics_search_failed'), TOAST_DEFAULT_MS);
      }
      return false;
    }
    if (token !== this.lyricsToken) {
      return false;
    }
    this.host.setLyricsLoading(false);
    this.lyricsLoadingToken = -1;
    const current: Song | undefined = this.host.getCurrentSong();
    if (current === undefined || current.id !== song.id) {
      return false;
    }
    if (result.cancelled) {
      return false;
    }
    if (result.content.length === 0) {
      this.host.setLyricsFailed(result.networkFailed);
      this.host.showToast(I18n.t(result.networkFailed ? 'lyrics_search_failed' : 'no_lyrics'),
        TOAST_DEFAULT_MS);
      return false;
    }
    this.onlineLyrics.remember(song.id, result.content, result.source);
    this.host.setLyricsCleared(false);
    this.host.setLyricsFailed(false);
    this.host.bumpLyricsSourceVersion();
    this.applyLyrics(result.content, song);
    this.host.showToast(I18n.t('lyrics_applied_online'), TOAST_DEFAULT_MS);
    return true;
  }

  /** 清除指定歌曲的歌词缓存；正在播放时同步清空歌词页。 */
  clearLyricsForSong(songId: string): void {
    const current: Song | undefined = this.host.getCurrentSong();
    if (current !== undefined && current.onlineOnly && current.id === songId) {
      this.clearOnlineLyrics(songId);
      return;
    }
    const index: number = this.host.indexOfId(songId);
    this.host.clearCloudLyricsApplied(songId);
    this.cache.deleteLyrics(songId);
    // 先删缓存再打标：deleteForSong 会清掉旧清除态。
    this.cache.markLyricsUserCleared(songId);
    if (index >= 0) {
      lyricsCloudSyncService.queueClear(this.host.getContext(), this.host.getSongs()[index]);
    }
    this.host.bumpLyricsSourceVersion();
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

  /** 在线歌词只清会话内存；标记 miss，保留“重新搜索”入口。 */
  private clearOnlineLyrics(songId: string): void {
    this.onlineLyrics.forget(songId);
    this.onlineLyrics.markMiss(songId);
    const current: Song | undefined = this.host.getCurrentSong();
    if (current !== undefined && current.onlineOnly && current.id === songId) {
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
    this.host.bumpLyricsSourceVersion();
    this.host.showToast(I18n.t('lyrics_cleared'), TOAST_DEFAULT_MS);
  }

  /** 读取指定歌曲缓存歌词的文件级偏移；无歌词返回 0。 */
  readLyricsOffset(songId: string): number {
    const content: string = this.lyricsContent(songId);
    return content.length > 0 ? readLrcOffset(content) : 0;
  }

  /** 偏移只对带时间码的歌词有意义。 */
  isLyricsOffsetAvailable(songId: string): boolean {
    const content: string = this.lyricsContent(songId);
    return content.length > 0 && hasTimedLyrics(content);
  }

  /**
   * 把新的偏移写入缓存歌词文件并立即重载当前曲。
   * 写入前统一清理旧 [offset] 标签，避免重复叠加。
   */
  setLyricsOffset(songId: string, offsetMs: number): boolean {
    const current: Song | undefined = this.host.getCurrentSong();
    if (current !== undefined && current.onlineOnly && current.id === songId) {
      const onlineContent: string = this.onlineLyrics.get(songId);
      if (onlineContent.length === 0 || !hasTimedLyrics(onlineContent)) {
        this.host.showToast(I18n.t('lyrics_offset_unavailable'), TOAST_DEFAULT_MS);
        return false;
      }
      const updated: string = writeLrcOffset(onlineContent, offsetMs);
      this.onlineLyrics.remember(songId, updated, this.onlineLyrics.getSource(songId));
      this.loadLyricsFromCache(current);
      return true;
    }
    const index: number = this.host.indexOfId(songId);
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
    if (index >= 0) {
      this.saveLyricsToCloud(this.host.getSongs()[index], updated, source.type, source.detail);
    }
    if (index >= 0 && this.host.getCurrentIndex() === index) {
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
      this.applyLyricsFromUri(song.id, uri);
    } catch (err) {
      Logger.warn('Lyrics', `pick local lyrics failed: ${(err as BusinessError).message}`);
      this.host.showToast(I18n.t('lyrics_select_failed'), TOAST_DEFAULT_MS);
    }
  }

  /** 把指定 .lrc 应用到歌曲；成功返回 true，读取或写入失败由本方法提示。 */
  applyLyricsFromUri(songId: string, uri: string): boolean {
    const index: number = this.host.indexOfId(songId);
    if (index < 0 || uri.length === 0) {
      return false;
    }
    const song: Song = this.host.getSongs()[index];
    if (!this.cache.importLyricsFromUri(uri, song.id)) {
      this.host.showToast(I18n.t('lyrics_read_failed'), TOAST_DEFAULT_MS);
      return false;
    }
    const imported: string = this.cache.loadLyrics(song.id);
    const importedSource: LyricsSource = this.cache.getLyricsSource(song.id);
    if (imported.length > 0) {
      this.host.clearCloudLyricsApplied(song.id);
      this.saveLyricsToCloud(song, imported, importedSource.type, importedSource.detail);
    }
    this.host.bumpLyricsSourceVersion();
    const currentIndex: number = this.host.getCurrentIndex();
    const songs: Song[] = this.host.getSongs();
    if (currentIndex >= 0 && currentIndex < songs.length && songs[currentIndex].id === song.id) {
      this.loadLyricsFromCache(song);
    }
    this.host.showToast(I18n.t('lyrics_applied'), TOAST_DEFAULT_MS);
    return true;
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
    const cached: string = this.cachedLyrics(song);
    if (cached.length > 0) {
      this.applyLyrics(cached, song);
    } else if (this.isLyricsUserCleared(song)) {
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

    const cached: string = this.cachedLyrics(song);
    if (!force) {
      if (cached.length > 0) {
        this.applyLyrics(cached, song);
        return;
      }
      const fromCloud: boolean = song.onlineOnly ? false : await this.loadLyricsFromCloud(song, token);
      if (fromCloud || token !== this.lyricsToken) {
        return;
      }
      if (this.isLyricsUserCleared(song)) {
        this.host.setLyricsCleared(true);
        Logger.info('Lyrics', `${song.title}: skip auto search (user cleared)`);
        return;
      }
      if (this.isLyricsMissed(song)) {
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
        this.markLyricsMissed(song);
      }
      this.host.bumpLyricsSourceVersion();
      Logger.info('Lyrics', `${song.title}: miss, networkFailed=${result.networkFailed}`);
      return;
    }
    Logger.info('Lyrics', `${song.title}: hit from ${result.source.length > 0 ? result.source : 'unknown'}`);
    if (this.rememberLyrics(song, result.content, 'api', result.source)) {
      this.host.clearCloudLyricsApplied(song.id);
      this.host.bumpLyricsSourceVersion();
      this.saveLyricsToCloud(song, result.content, 'api', result.source);
    }
    this.applyLyrics(result.content, song);
  }

  /** 另存为前确保有歌词；本地无缓存时先查云端，再在线拉取。用户已清除时不回填。 */
  async ensureLyricsForSave(song: Song): Promise<string> {
    const cached: string = this.cache.loadLyrics(song.id);
    if (cached.length > 0) {
      return cached;
    }
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context !== undefined) {
      const fromCloud: boolean = await lyricsCloudSyncService.pull(context, song, this.cache);
      if (fromCloud) {
        const cloudContent: string = this.cache.loadLyrics(song.id);
        if (cloudContent.length > 0) {
          this.host.markCloudLyricsApplied(song.id);
          return cloudContent;
        }
        if (this.cache.isLyricsUserCleared(song.id)) {
          this.host.clearCloudLyricsApplied(song.id);
          return '';
        }
      }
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
        this.host.clearCloudLyricsApplied(song.id);
        this.host.bumpLyricsSourceVersion();
        this.saveLyricsToCloud(song, result.content, 'api', result.source);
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

  /** 账号切换/退出登录后允许下一次同步重新做本地歌词回填。 */
  resetCloudMergeState(): void {
    this.cloudReconciled = false;
    this.lastLyricsAutoLoadSongId = '';
    this.lastLyricsAutoLoadAt = 0;
  }

  /** 云同步完成：首次回填旧歌词，随后把云端变更合并到已有本地歌词。 */
  onCloudSyncCompleted(): void {
    this.pullCloudLyricsFromCloud().catch((err: BusinessError) => {
      Logger.warn('LyricsCloud', `merge cloud lyrics failed: ${err.code} ${err.message}`);
    });
  }

  /** 拉取云端歌词并回填本地；重复调用复用同一个合并 Promise。 */
  async pullCloudLyricsFromCloud(force: boolean = false): Promise<void> {
    if (!force && !cloudSyncService.didLastSyncInclude(TABLE_SONG_LYRICS)) {
      return;
    }
    const running: Promise<void> | undefined = this.cloudMergePromise;
    if (running !== undefined) {
      return running;
    }
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      return;
    }
    const merge: Promise<void> = this.runCloudLyricsMerge(context)
      .catch((err: BusinessError) => {
        Logger.warn('LyricsCloud', `merge cloud lyrics failed: ${err.code} ${err.message}`);
      })
      .finally(() => {
        this.cloudMergePromise = undefined;
      });
    this.cloudMergePromise = merge;
    return merge;
  }

  /** 云同步后：当前来源为云同步且云端正文变化时，立即刷新当前歌词页。 */
  private async refreshCloudSourcedCurrent(context: common.UIAbilityContext): Promise<void> {
    const songs: Song[] = this.host.getSongs();
    const index: number = this.host.getCurrentIndex();
    if (index < 0 || index >= songs.length) {
      return;
    }
    const song: Song = songs[index];
    if (!this.host.isCloudLyricsApplied(song.id)) {
      return;
    }
    let refreshed: boolean = false;
    try {
      refreshed = await lyricsCloudSyncService.refreshIfCloudDiffers(context, song, this.cache,
        (): boolean => this.host.isCloudLyricsApplied(song.id));
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('LyricsCloud', `refresh cloud lyrics failed: ${err.code} ${err.message}`);
      return;
    }
    if (!refreshed) {
      return;
    }
    // 异步查询期间可能切歌或切换来源，重新校验后再刷 UI。
    const nowIndex: number = this.host.getCurrentIndex();
    const nowSongs: Song[] = this.host.getSongs();
    if (nowIndex < 0 || nowIndex >= nowSongs.length ||
      nowSongs[nowIndex].id !== song.id || !this.host.isCloudLyricsApplied(song.id)) {
      return;
    }
    this.host.bumpLyricsSourceVersion();
    this.host.markCloudLyricsApplied(song.id);
    this.loadLyricsFromCache(nowSongs[nowIndex]);
  }

  private async runCloudLyricsMerge(context: common.UIAbilityContext): Promise<void> {
    const songs: Song[] = this.host.getSongs();
    if (songs.length === 0) {
      return;
    }
    // 当前来源是云同步：先按云端正文即时刷新，避免时间戳冲突导致旧歌词留在页面。
    await this.refreshCloudSourcedCurrent(context);
    if (!this.cloudReconciled) {
      try {
        const written: number =
          await lyricsCloudSyncService.reconcileLocal(context, songs, this.cache);
        this.cloudReconciled = true;
        Logger.info('LyricsCloud', `initial cloud reconcile rows=${written}`);
      } catch (error) {
        const err = error as BusinessError;
        Logger.warn('LyricsCloud', `reconcile local lyrics failed: ${err.code} ${err.message}`);
      }
    }
    const changed: string[] =
      await lyricsCloudSyncService.materialize(this.host.getSongs(), this.cache);
    if (changed.length === 0) {
      return;
    }
    const currentIndex: number = this.host.getCurrentIndex();
    const currentSongs: Song[] = this.host.getSongs();
    if (currentIndex >= 0 && currentIndex < currentSongs.length &&
      changed.indexOf(currentSongs[currentIndex].id) >= 0) {
      this.loadLyricsFromCache(currentSongs[currentIndex]);
    }
  }

  /** 本地无歌词时按需查云端行；返回是否由云端处理。 */
  private async loadLyricsFromCloud(song: Song, token: number): Promise<boolean> {
    if (song.onlineOnly) {
      return false;
    }
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      return false;
    }
    try {
      const handled: boolean = await lyricsCloudSyncService.pull(context, song, this.cache);
      if (token !== this.lyricsToken) {
        return true;
      }
      if (!handled) {
        return false;
      }
      const cached: string = this.cache.loadLyrics(song.id);
      if (cached.length > 0) {
        this.applyLyrics(cached, song);
        this.host.markCloudLyricsApplied(song.id);
      } else if (this.cache.isLyricsUserCleared(song.id)) {
        this.host.setLyricsCleared(true);
        this.host.clearCloudLyricsApplied(song.id);
      }
      this.host.bumpLyricsSourceVersion();
      return true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('LyricsCloud', `pull cloud lyrics failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  private saveLyricsToCloud(song: Song, content: string, sourceType: string,
    sourceDetail: string): void {
    if (song.onlineOnly) {
      return;
    }
    lyricsCloudSyncService.queueSave(this.host.getContext(), song, content, sourceType, sourceDetail);
  }

  /** 云同步歌词是否可用：登录且云同步已启用。 */
  private isCloudLyricsAvailable(): boolean {
    return AccountService.load().isLoggedIn() &&
      cloudSyncService.isStateLoaded() &&
      cloudSyncService.isEnabled();
  }

  /** 进入播放页/歌词页时确保当前歌曲歌词：本地 → 云端 → 在线源。 */
  ensureLyricsForCurrent(): void {
    const song: Song | undefined = this.currentSong();
    if (song === undefined) {
      return;
    }
    if (this.hasLyrics(song) || this.isLyricsUserCleared(song)) {
      return;
    }
    if (this.lyricsLoadingToken >= 0) {
      return;
    }
    if (this.autoLoadInFlightSongId === song.id) {
      return;
    }
    // 云同步可用时优先查云端，不受 1 秒节流限制；仅云不可用时限制在线补拉频率。
    if (!this.isCloudLyricsAvailable()) {
      const now: number = Date.now();
      if (song.id === this.lastLyricsAutoLoadSongId && now - this.lastLyricsAutoLoadAt < 1000) {
        return;
      }
      this.lastLyricsAutoLoadSongId = song.id;
      this.lastLyricsAutoLoadAt = now;
    }
    this.autoLoadInFlightSongId = song.id;
    this.loadLyrics(song, false)
      .catch((err: BusinessError) => {
        Logger.warn('Lyrics', `ensure lyrics failed: ${err.code} ${err.message}`);
      })
      .finally(() => {
        if (this.autoLoadInFlightSongId === song.id) {
          this.autoLoadInFlightSongId = '';
        }
      });
  }

  /** 来源菜单“云同步”：按当前歌曲手动拉取云端歌词。 */
  private async pullCloudLyrics(songId: string): Promise<boolean> {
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
    let handled: boolean = false;
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context !== undefined) {
      try {
        handled = await lyricsCloudSyncService.pull(context, song, this.cache, true);
      } catch (error) {
        const err = error as BusinessError;
        Logger.warn('LyricsCloud', `manual pull cloud lyrics failed: ${err.code} ${err.message}`);
      }
    }
    if (isCurrent) {
      if (token !== this.lyricsToken) {
        return false;
      }
      this.host.setLyricsLoading(false);
      this.lyricsLoadingToken = -1;
      if (handled) {
        this.loadLyricsFromCache(song);
        this.host.bumpLyricsSourceVersion();
      }
    } else if (handled) {
      this.host.bumpLyricsSourceVersion();
    }
    if (handled) {
      const cleared: boolean = this.cache.isLyricsUserCleared(song.id);
      if (cleared) {
        this.host.clearCloudLyricsApplied(song.id);
      } else {
        this.host.markCloudLyricsApplied(song.id);
      }
      this.host.showToast(I18n.t(cleared ? 'lyrics_cleared' : 'lyrics_applied_cloud'),
        TOAST_DEFAULT_MS);
    } else {
      this.host.showToast(I18n.t('cloud_lyrics_unavailable'), TOAST_DEFAULT_MS);
    }
    return handled;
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
    this.lyricsRaw = this.buildStandardLrc(estimated);
    this.audio.setLyrics(this.lyricsRaw, this.currentLyricText(), this.nextLyricText());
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

  /** 当前行之后第一条非空且不重复的歌词，用于卡片第二行预览。 */
  private nextLyricText(): string {
    const index: number = this.host.getCurrentLyricIndex();
    const lines: LyricsLine[] = this.currentLines();
    if (index < 0 || index >= lines.length) {
      return '';
    }
    const current: string = lines[index].text.trim();
    for (let i = index + 1; i < lines.length; i++) {
      const text: string = lines[i].text.trim();
      if (text.length === 0 || text === current) {
        continue;
      }
      return text;
    }
    return '';
  }

  private currentLines(): LyricsLine[] {
    return this.host.getLyricsLines();
  }

  /** 拉取歌词：有手动来源偏好时先试偏好源，未命中再回退多源搜索。 */
  private async searchLyricsForSong(song: Song): Promise<LyricsResult> {
    if (song.onlineOnly) {
      return this.service.search(song.title, song.artist, song.durationMs);
    }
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
      this.audio.setLyrics(this.lyricsRaw, this.currentLyricText(), this.nextLyricText());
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
