import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { I18n } from '../../common/I18n';
import { SongKey } from '../../common/SongKey';
import { TOAST_DEFAULT_MS } from '../../common/UiTiming';
import { Song } from '../../model/Song';
import { LyricsCacheAccess } from '../../service/storage/LyricsCacheAccess';
import { OnlineLyricsResult, OnlineLyricsService } from '../../service/OnlineLyricsService';
import { LyricsCloudSyncBridge } from './LyricsCloudSyncBridge';
import { LyricsHost, LyricsRequestSession } from './LyricsHost';
import { isPreferredSourceFinal } from './LyricsRules';
import { LyricsTimelinePresenter } from './LyricsTimelinePresenter';
import { NasLyricsMemory } from './NasLyricsMemory';

/**
 * 歌词在线多源检索与在线歌曲的会话内歌词。
 * 请求代际与 LyricsController 共享，命中后经 presenter 应用、经云桥排队写入。
 */
export class LyricsOnlineSearch {
  private cache: LyricsCacheAccess;
  private service: OnlineLyricsService;
  /** 另存为前补歌词使用独立请求代际，避免取消当前歌曲的在途歌词加载。 */
  private saveAsLyricsService: OnlineLyricsService = new OnlineLyricsService();
  private host: LyricsHost;
  private session: LyricsRequestSession;
  private presenter: LyricsTimelinePresenter;
  private cloud: LyricsCloudSyncBridge<common.UIAbilityContext>;
  /** 在线歌词仅会话内缓存；不写歌词文件或云端。 */
  readonly memory: NasLyricsMemory = new NasLyricsMemory();

  constructor(cache: LyricsCacheAccess, service: OnlineLyricsService, host: LyricsHost,
    session: LyricsRequestSession, presenter: LyricsTimelinePresenter,
    cloud: LyricsCloudSyncBridge<common.UIAbilityContext>) {
    this.cache = cache;
    this.service = service;
    this.host = host;
    this.session = session;
    this.presenter = presenter;
    this.cloud = cloud;
  }

  nasLyricsSource(songId: string): string {
    return this.memory.getSource(songId);
  }

  /** 手动指定在线歌词源检索；命中后写入缓存并更新当前歌曲。 */
  async searchLyricsFromSource(songId: string, source: string): Promise<boolean> {
    const online: Song | undefined = this.host.getCurrentSong();
    if (online !== undefined && online.remoteOnly && online.id === songId) {
      return await this.searchOnlineLyricsSource(online, source);
    }
    const index: number = this.host.indexOfId(songId);
    if (index < 0) {
      return false;
    }
    if (source === 'cloud') {
      return this.cloud.pullCloudLyrics(songId);
    }
    const song: Song = this.host.getSongs()[index];
    const isCurrent: boolean = this.host.getCurrentIndex() === index;
    let token: number = -1;
    if (isCurrent) {
      token = ++this.session.token;
      this.session.loadingToken = token;
      this.host.setLyricsCleared(false);
      this.host.setLyricsLoading(true);
      this.host.setLyricsFailed(false);
    }
    let result: OnlineLyricsResult = new OnlineLyricsResult('', true);
    try {
      result = await this.service.searchSource(source, song.title, song.artist, song.durationMs);
    } catch (err) {
      Logger.warn('Lyrics', `search source failed: ${(err as BusinessError).message}`);
      if (isCurrent && token === this.session.token) {
        this.host.setLyricsLoading(false);
        this.session.loadingToken = -1;
        this.host.setLyricsFailed(true);
      }
      this.host.showToast(I18n.t('lyrics_search_failed'), TOAST_DEFAULT_MS);
      return false;
    }
    if (isCurrent) {
      if (token !== this.session.token) {
        return false;
      }
      this.host.setLyricsLoading(false);
      this.session.loadingToken = -1;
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
      this.host.recomputeLyricsSourceSignature();
      this.cloud.saveLyricsToCloud(song, result.content, 'api', result.source);
    }
    if (isCurrent) {
      this.presenter.applyLyrics(result.content, song);
      this.host.setLyricsCleared(false);
      this.host.setLyricsFailed(false);
      this.host.setLyricsLoading(false);
      this.host.recomputeLyricsSourceSignature();
    }
    this.host.showToast(I18n.t('lyrics_applied_online'), TOAST_DEFAULT_MS);
    return true;
  }

  /** 在线歌曲按指定来源换歌词；结果只写会话内缓存。 */
  private async searchOnlineLyricsSource(song: Song, source: string): Promise<boolean> {
    if (source === 'cloud') {
      return false;
    }
    const token: number = ++this.session.token;
    this.session.loadingToken = token;
    this.host.setLyricsCleared(false);
    this.host.setLyricsLoading(true);
    this.host.setLyricsFailed(false);
    let result: OnlineLyricsResult = new OnlineLyricsResult('', true);
    try {
      result = await this.service.searchSource(source, song.title, song.artist, song.durationMs);
    } catch (err) {
      Logger.warn('Lyrics', `online source search failed: ${(err as BusinessError).message}`);
      if (token === this.session.token) {
        this.host.setLyricsLoading(false);
        this.session.loadingToken = -1;
        this.host.setLyricsFailed(true);
        this.host.showToast(I18n.t('lyrics_search_failed'), TOAST_DEFAULT_MS);
      }
      return false;
    }
    if (token !== this.session.token) {
      return false;
    }
    this.host.setLyricsLoading(false);
    this.session.loadingToken = -1;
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
    this.memory.remember(song.id, result.content, result.source);
    this.host.setLyricsCleared(false);
    this.host.setLyricsFailed(false);
    this.host.recomputeLyricsSourceSignature();
    this.presenter.applyLyrics(result.content, song);
    this.host.showToast(I18n.t('lyrics_applied_online'), TOAST_DEFAULT_MS);
    return true;
  }

  /** 拉取歌词：有手动来源偏好时先试偏好源，未命中再回退多源搜索。 */
  searchLyricsForSong(song: Song): Promise<OnlineLyricsResult> {
    return this.searchWithService(this.service, song);
  }

  /** 另存为前补歌词：走独立检索实例，不打断当前歌曲的歌词加载。 */
  searchLyricsForSave(song: Song): Promise<OnlineLyricsResult> {
    return this.searchWithService(this.saveAsLyricsService, song);
  }

  cancelSaveSearch(): void {
    this.saveAsLyricsService.cancel();
  }

  private async searchWithService(service: OnlineLyricsService, song: Song): Promise<OnlineLyricsResult> {
    if (song.remoteOnly) {
      return service.search(song.title, song.artist, song.durationMs);
    }
    const songKey: string = SongKey.of(song);
    const preferred: string = this.cache.getLyricsSourcePreference(songKey);
    if (preferred.length === 0) {
      return service.search(song.title, song.artist, song.durationMs);
    }
    const manual: OnlineLyricsResult =
      await service.searchSource(preferred, song.title, song.artist, song.durationMs);
    if (isPreferredSourceFinal(manual.cancelled, manual.content)) {
      return manual;
    }
    return service.search(song.title, song.artist, song.durationMs);
  }
}
