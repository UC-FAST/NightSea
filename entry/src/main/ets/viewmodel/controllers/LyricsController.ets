import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { I18n } from '../../common/I18n';
import { CloudLyricsRecordSource } from '../../common/CloudLyricsSourceRules';
import { TOAST_DEFAULT_MS } from '../../common/Timing';
import { Song } from '../../model/Song';
import { stripLyricsAuxSections } from '../../model/Lyrics';
import { AudioImportAccess } from '../../service/storage/AudioImportAccess';
import { LyricsCacheAccess } from '../../service/storage/LyricsCacheAccess';
import { OnlineLyricsResult, OnlineLyricsService } from '../../service/OnlineLyricsService';
import { cloudLyricsSyncService } from '../../service/CloudLyricsSyncService';
import { LyricsCloudGatewayImpl } from './LyricsCloudGatewayImpl';
import { LyricsCloudSyncBridge } from './LyricsCloudSyncBridge';
import { LyricsHost, LyricsRequestSession } from './LyricsHost';
import { LyricsLocalFiles, LyricsLocalFilesOps } from './LyricsLocalFiles';
import { LyricsOnlineSearch } from './LyricsOnlineSearch';
import { isAutoLoadThrottled } from './LyricsRules';
import { LyricsPlaybackOutput, LyricsTimelinePresenter } from './LyricsTimelinePresenter';
import { NasLyricsMemory } from './NasLyricsMemory';

export { LyricsHost } from './LyricsHost';

/**
 * 歌词缓存/状态与加载编排。
 * 在线检索、云同步、本地 .lrc/偏移、解析与播控输出分别委托给子模块；
 * 歌词观察状态仍由 PlayerViewModel 持有，本控制器只负责行为与请求代际。
 */
export class LyricsController {
  private cache: LyricsCacheAccess;
  private service: OnlineLyricsService;
  private host: LyricsHost;
  /** 请求代际：与在线检索/云同步子模块共享。 */
  private session: LyricsRequestSession = new LyricsRequestSession();
  /** 云不可用时的自动补拉节流，避免重复查询同一首歌。 */
  private lastLyricsAutoLoadSongId: string = '';
  private lastLyricsAutoLoadAt: number = 0;
  /** 同曲自动加载在途标记：云端查询阶段也要避免重复进入。 */
  private autoLoadInFlightSongId: string = '';
  private presenter: LyricsTimelinePresenter;
  private cloud: LyricsCloudSyncBridge<common.UIAbilityContext>;
  private online: LyricsOnlineSearch;
  private localFiles: LyricsLocalFiles;
  /** NAS 歌曲歌词仅会话内缓存；实例由 LyricsOnlineSearch 持有。 */
  private nasLyrics: NasLyricsMemory;

  constructor(cache: LyricsCacheAccess, imports: AudioImportAccess, service: OnlineLyricsService,
    audio: LyricsPlaybackOutput, host: LyricsHost) {
    this.cache = cache;
    this.service = service;
    this.host = host;
    this.presenter = new LyricsTimelinePresenter(audio, host);
    this.cloud = new LyricsCloudSyncBridge<common.UIAbilityContext>(cache, host, this.session,
      this.presenter, (song: Song): void => this.loadLyricsFromCache(song), new LyricsCloudGatewayImpl());
    this.online = new LyricsOnlineSearch(cache, service, host, this.session, this.presenter, this.cloud);
    this.nasLyrics = this.online.memory;
    const localOps: LyricsLocalFilesOps = {
      lyricsContent: (songId: string): string => this.lyricsContent(songId),
      loadLyricsFromCache: (song: Song): void => this.loadLyricsFromCache(song)
    };
    this.localFiles = new LyricsLocalFiles(cache, imports, host, this.nasLyrics, this.cloud, localOps);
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
    return song.nasOnly ? this.nasLyrics.get(song.id) : this.cache.loadLyrics(song.id);
  }

  private hasLyrics(song: Song): boolean {
    return song.nasOnly ? this.nasLyrics.has(song.id) : this.cache.hasLyrics(song.id);
  }

  private rememberLyrics(song: Song, content: string, sourceType: string = '',
    sourceDetail: string = ''): boolean {
    if (song.nasOnly) {
      this.nasLyrics.remember(song.id, content, sourceDetail);
      return this.nasLyrics.has(song.id);
    }
    return this.cache.saveLyrics(song.id, content, sourceType, sourceDetail);
  }

  private isLyricsMissed(song: Song): boolean {
    return song.nasOnly ? this.nasLyrics.isMiss(song.id) : this.cache.isLyricsMissed(song.id);
  }

  private markLyricsMissed(song: Song): void {
    if (song.nasOnly) {
      this.nasLyrics.markMiss(song.id);
      return;
    }
    this.cache.markLyricsMissed(song.id);
  }

  private isLyricsUserCleared(song: Song): boolean {
    return song.nasOnly ? false : this.cache.isLyricsUserCleared(song.id);
  }

  refreshLyrics(): void {
    const song: Song | undefined = this.currentSong();
    if (song === undefined) {
      return;
    }
    this.nasLyrics.clearMiss(song.id);
    this.loadLyrics(song, true);
  }

  /** NAS 元数据晚到时清除该在线歌曲的会话内 miss，允许使用新标题重新检索。 */
  clearNasLyricsMiss(songId: string): void {
    this.nasLyrics.clearMiss(songId);
  }

  nasLyricsSource(songId: string): string {
    return this.online.nasLyricsSource(songId);
  }

  /** 当前歌曲歌词内容：在线读会话内存，本地读歌词缓存。 */
  lyricsContent(songId: string): string {
    const current: Song | undefined = this.currentSong();
    if (current !== undefined && current.nasOnly && current.id === songId) {
      return this.nasLyrics.get(songId);
    }
    return this.cache.loadLyrics(songId);
  }

  /** 手动指定在线歌词源检索；命中后写入缓存并更新当前歌曲。 */
  searchLyricsFromSource(songId: string, source: string): Promise<boolean> {
    return this.online.searchLyricsFromSource(songId, source);
  }

  /** 清除指定歌曲的歌词缓存；正在播放时同步清空歌词页。 */
  clearLyricsForSong(songId: string): void {
    const current: Song | undefined = this.host.getCurrentSong();
    if (current !== undefined && current.nasOnly && current.id === songId) {
      this.clearNasLyrics(songId);
      return;
    }
    const index: number = this.host.indexOfId(songId);
    this.host.clearCloudLyricsApplied(songId);
    this.cache.deleteLyrics(songId);
    // 先删缓存再打标：deleteForSong 会清掉旧清除态。
    this.cache.markLyricsUserCleared(songId);
    if (index >= 0) {
      cloudLyricsSyncService.queueClear(this.host.getContext(), this.host.getSongs()[index]);
    }
    this.host.recomputeLyricsSourceSignature();
    if (index >= 0 && index === this.host.getCurrentIndex()) {
      this.session.token++;
      this.session.loadingToken = -1;
      this.presenter.clearRaw();
      this.host.setLyricsCleared(true);
      this.host.setLyricsLines([]);
      this.host.setCurrentLyricIndex(-1);
      this.host.setLyricsLoading(false);
      this.host.setLyricsFailed(false);
      this.host.setLyricsNoTimeline(false);
      this.presenter.clearAudio();
    }
    this.host.showToast(I18n.t('lyrics_cleared'), TOAST_DEFAULT_MS);
  }

  /** NAS 歌词只清会话内存；标记 miss，保留“重新搜索”入口。 */
  private clearNasLyrics(songId: string): void {
    this.nasLyrics.forget(songId);
    this.nasLyrics.markMiss(songId);
    const current: Song | undefined = this.host.getCurrentSong();
    if (current !== undefined && current.nasOnly && current.id === songId) {
      this.session.token++;
      this.session.loadingToken = -1;
      this.presenter.clearRaw();
      this.host.setLyricsCleared(true);
      this.host.setLyricsLines([]);
      this.host.setCurrentLyricIndex(-1);
      this.host.setLyricsLoading(false);
      this.host.setLyricsFailed(false);
      this.host.setLyricsNoTimeline(false);
      this.presenter.clearAudio();
    }
    this.host.recomputeLyricsSourceSignature();
    this.host.showToast(I18n.t('lyrics_cleared'), TOAST_DEFAULT_MS);
  }

  /** 把新的偏移写入缓存歌词文件并立即重载当前曲。 */
  setLyricsOffset(songId: string, offsetMs: number): boolean {
    return this.localFiles.setLyricsOffset(songId, offsetMs);
  }

  /** 手动选择本地 .lrc，覆盖该歌曲当前歌词并记录来源路径。 */
  pickLocalLyrics(songId: string): Promise<void> {
    return this.localFiles.pickLocalLyrics(songId);
  }

  /** 把指定 .lrc 应用到歌曲；成功返回 true，读取或写入失败由本方法提示。 */
  applyLyricsFromUri(songId: string, uri: string): boolean {
    return this.localFiles.applyLyricsFromUri(songId, uri);
  }

  /** 仅从本地缓存恢复歌词，不发起网络请求；用于启动时恢复上次歌曲。 */
  loadLyricsFromCache(song: Song): void {
    this.session.token++;
    this.session.loadingToken = -1;
    this.presenter.clearRaw();
    this.host.setLyricsCleared(false);
    this.host.setLyricsLines([]);
    this.host.setCurrentLyricIndex(-1);
    this.host.setLyricsFailed(false);
    this.host.setLyricsNoTimeline(false);
    this.host.setLyricsLoading(false);
    this.presenter.clearAudio();
    const cached: string = this.cachedLyrics(song);
    if (cached.length > 0) {
      this.presenter.applyLyrics(cached, song);
    } else if (this.isLyricsUserCleared(song)) {
      this.host.setLyricsCleared(true);
    }
  }

  async loadLyrics(song: Song, force: boolean): Promise<void> {
    const token: number = ++this.session.token;
    this.session.loadingToken = -1;
    this.presenter.clearRaw();
    this.host.setLyricsCleared(false);
    this.host.setLyricsLines([]);
    this.host.setCurrentLyricIndex(-1);
    this.host.setLyricsFailed(false);
    this.host.setLyricsNoTimeline(false);
    this.host.setLyricsLoading(false);
    this.presenter.clearAudio();

    const cached: string = this.cachedLyrics(song);
    if (!force) {
      if (cached.length > 0) {
        this.presenter.applyLyrics(cached, song);
        return;
      }
      const fromCloud: boolean = song.nasOnly ? false : await this.cloud.loadLyricsFromCloud(song, token);
      if (fromCloud || token !== this.session.token) {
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
    this.session.loadingToken = token;
    let result: OnlineLyricsResult = new OnlineLyricsResult('', false);
    try {
      result = await this.online.searchLyricsForSong(song);
    } catch (err) {
      result = new OnlineLyricsResult('', true);
      Logger.warn('Lyrics', `search failed: ${(err as BusinessError).message}`);
    } finally {
      if (this.session.loadingToken === token) {
        this.host.setLyricsLoading(false);
        this.session.loadingToken = -1;
      }
    }
    if (token !== this.session.token || result.cancelled) {
      return;
    }
    if (result.content.length === 0) {
      this.host.setLyricsFailed(result.networkFailed);
      this.presenter.clearAudio();
      if (!result.networkFailed) {
        this.markLyricsMissed(song);
      }
      this.host.recomputeLyricsSourceSignature();
      Logger.info('Lyrics', `${song.title}: miss, networkFailed=${result.networkFailed}`);
      return;
    }
    Logger.info('Lyrics', `${song.title}: hit from ${result.source.length > 0 ? result.source : 'unknown'}`);
    if (this.rememberLyrics(song, result.content, 'api', result.source)) {
      this.host.clearCloudLyricsApplied(song.id);
      this.host.recomputeLyricsSourceSignature();
      this.cloud.saveLyricsToCloud(song, result.content, 'api', result.source);
    }
    this.presenter.applyLyrics(result.content, song);
  }

  /** 另存为前确保有歌词；本地无缓存时先查云端，再在线拉取。用户已清除时不回填。 */
  async ensureLyricsForSave(song: Song): Promise<string> {
    const cached: string = this.cache.loadLyrics(song.id);
    if (cached.length > 0) {
      return stripLyricsAuxSections(cached);
    }
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context !== undefined) {
      const fromCloud: boolean = await cloudLyricsSyncService.pull(context, song, this.cache);
      if (fromCloud) {
        const cloudContent: string = this.cache.loadLyrics(song.id);
        if (cloudContent.length > 0) {
          this.host.markCloudLyricsApplied(song.id);
          return stripLyricsAuxSections(cloudContent);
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
      const result: OnlineLyricsResult = await this.online.searchLyricsForSave(song);
      if (result.cancelled || result.content.length === 0) {
        return '';
      }
      Logger.info('Save', `fetched lyrics before save: ${song.title}`);
      if (this.cache.saveLyrics(song.id, result.content, 'api', result.source)) {
        this.host.clearCloudLyricsApplied(song.id);
        this.host.recomputeLyricsSourceSignature();
        this.cloud.saveLyricsToCloud(song, result.content, 'api', result.source);
      }
      const songs: Song[] = this.host.getSongs();
      const currentIndex: number = this.host.getCurrentIndex();
      if (currentIndex >= 0 && currentIndex < songs.length && songs[currentIndex].id === song.id) {
        this.presenter.applyLyrics(result.content, song);
      }
      return stripLyricsAuxSections(result.content);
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
    this.cloud.resetReconciled();
    this.lastLyricsAutoLoadSongId = '';
    this.lastLyricsAutoLoadAt = 0;
  }

  /** 云同步完成：首次回填旧歌词，随后把云端变更合并到已有本地歌词。 */
  onCloudSyncCompleted(): void {
    this.cloud.onCloudSyncCompleted();
  }

  /** 拉取云端歌词并回填本地；重复调用复用同一个合并 Promise。 */
  pullCloudLyricsFromCloud(force: boolean = false): Promise<void> {
    return this.cloud.pullCloudLyricsFromCloud(force);
  }

  /** 查询指定歌曲云端歌词记录的来源分类；只读，用于来源菜单标注。 */
  async queryCloudLyricsRecordSource(song: Song): Promise<CloudLyricsRecordSource> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || song.nasOnly) {
      return CloudLyricsRecordSource.NONE;
    }
    try {
      return await cloudLyricsSyncService.queryRecordSource(context, song);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('LyricsCloud',
        `query cloud lyric source failed: ${err.code} ${err.message}`);
      return CloudLyricsRecordSource.NONE;
    }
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
    if (this.session.loadingToken >= 0) {
      return;
    }
    if (this.autoLoadInFlightSongId === song.id) {
      return;
    }
    // 云同步可用时优先查云端，不受 1 秒节流限制；仅云不可用时限制在线补拉频率。
    if (!this.cloud.isCloudLyricsAvailable()) {
      const now: number = Date.now();
      if (isAutoLoadThrottled(song.id, this.lastLyricsAutoLoadSongId, this.lastLyricsAutoLoadAt, now)) {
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

  /** 播放进度推进时同步当前歌词行；无歌词时无操作。 */
  syncLineIndex(positionMs: number): void {
    this.presenter.syncLineIndex(positionMs);
  }

  /** 点击歌词行后把高亮锁定到该行；同一时间戳多行时不再被二分查找拉到组末行。 */
  selectLine(index: number): void {
    this.presenter.selectLine(index);
  }

  /** 时长就绪后为无时间轴歌词补估算时间，并同步播控中心/桌面歌词。 */
  retimeForDuration(durationMs: number): void {
    this.presenter.retimeForDuration(durationMs);
  }

  /** 翻译/罗马音显示开关变化后：按最新开关刷新播控中心/桌面歌词/卡片输出。 */
  refreshLyricsDisplay(): void {
    this.presenter.refreshDisplay();
  }

  /** 清空当前歌词与请求代际；clearAudio 为 true 时同时清空播控中心歌词。 */
  resetState(clearAudio: boolean): void {
    this.session.token++;
    this.session.loadingToken = -1;
    this.presenter.clearRaw();
    this.host.setLyricsLines([]);
    this.host.setCurrentLyricIndex(-1);
    this.host.setLyricsLoading(false);
    this.host.setLyricsFailed(false);
    this.host.setLyricsNoTimeline(false);
    if (clearAudio) {
      this.presenter.clearAudio();
    }
  }

  /** 清缓存专用：先中止在途请求，再清空状态并重算歌词来源签名。 */
  resetForCacheClear(): void {
    this.service.cancel();
    this.online.cancelSaveSearch();
    this.session.token++;
    this.session.loadingToken = -1;
    this.presenter.clearRaw();
    this.host.setLyricsLines([]);
    this.host.setCurrentLyricIndex(-1);
    this.host.setLyricsLoading(false);
    this.host.setLyricsFailed(false);
    this.host.setLyricsNoTimeline(false);
    this.presenter.clearAudio();
    this.host.recomputeLyricsSourceSignature();
  }

  currentLyricText(): string {
    return this.presenter.currentLyricText();
  }

  /** 释放主检索与另存为隔离检索的在途请求。 */
  release(): void {
    this.service.release();
    this.online.cancelSaveSearch();
  }
}
