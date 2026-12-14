import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { I18n } from '../../common/I18n';
import { TOAST_DEFAULT_MS } from '../../common/Timing';
import { Song } from '../../model/Song';
import { AccountService } from '../../service/AccountService';
import { LyricsCacheAccess } from '../../service/cache/LyricsCacheAccess';
import { cloudSyncService } from '../../service/CloudSyncService';
import { TABLE_SONG_LYRICS } from '../../service/cloud/CloudTableDefinitions';
import { lyricsCloudSyncService } from '../../service/LyricsCloudSyncService';
import { LyricsHost, LyricsRequestSession } from './LyricsHost';
import { LyricsTimelinePresenter } from './LyricsTimelinePresenter';

/**
 * 歌词云同步桥：同步完成后的合并/回填、按需拉取、手动拉取与写入排队。
 * 请求代际与 LyricsController 共享；本地缓存重载回调到控制器的 loadLyricsFromCache。
 */
export class LyricsCloudSyncBridge {
  private cache: LyricsCacheAccess;
  private host: LyricsHost;
  private session: LyricsRequestSession;
  private presenter: LyricsTimelinePresenter;
  private reloadFromCache: (song: Song) => void;
  /** 首次歌词云同步后做一次本地回填；失败时下次同步重试。 */
  private cloudReconciled: boolean = false;
  private cloudMergePromise: Promise<void> | undefined = undefined;

  constructor(cache: LyricsCacheAccess, host: LyricsHost, session: LyricsRequestSession,
    presenter: LyricsTimelinePresenter, reloadFromCache: (song: Song) => void) {
    this.cache = cache;
    this.host = host;
    this.session = session;
    this.presenter = presenter;
    this.reloadFromCache = reloadFromCache;
  }

  /** 账号切换/退出登录后允许下一次同步重新做本地歌词回填。 */
  resetReconciled(): void {
    this.cloudReconciled = false;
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
    this.reloadFromCache(nowSongs[nowIndex]);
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
      this.reloadFromCache(currentSongs[currentIndex]);
    }
  }

  /** 本地无歌词时按需查云端行；返回是否由云端处理。 */
  async loadLyricsFromCloud(song: Song, token: number): Promise<boolean> {
    if (song.onlineOnly) {
      return false;
    }
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      return false;
    }
    try {
      const handled: boolean = await lyricsCloudSyncService.pull(context, song, this.cache);
      if (token !== this.session.token) {
        return true;
      }
      if (!handled) {
        return false;
      }
      const cached: string = this.cache.loadLyrics(song.id);
      if (cached.length > 0) {
        this.presenter.applyLyrics(cached, song);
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

  saveLyricsToCloud(song: Song, content: string, sourceType: string,
    sourceDetail: string): void {
    if (song.onlineOnly) {
      return;
    }
    lyricsCloudSyncService.queueSave(this.host.getContext(), song, content, sourceType, sourceDetail);
  }

  /** 云同步歌词是否可用：登录且云同步已启用。 */
  isCloudLyricsAvailable(): boolean {
    return AccountService.load().isLoggedIn() &&
      cloudSyncService.isStateLoaded() &&
      cloudSyncService.isEnabled();
  }

  /** 来源菜单“云同步”：按当前歌曲手动拉取云端歌词。 */
  async pullCloudLyrics(songId: string): Promise<boolean> {
    const index: number = this.host.indexOfId(songId);
    if (index < 0) {
      return false;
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
      if (token !== this.session.token) {
        return false;
      }
      this.host.setLyricsLoading(false);
      this.session.loadingToken = -1;
      if (handled) {
        this.reloadFromCache(song);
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
}
