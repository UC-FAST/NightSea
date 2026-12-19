import { image } from '@kit.ImageKit';
import { I18n } from '../../common/I18n';
import { TOAST_DEFAULT_MS } from '../../common/Timing';
import { PlayModeType } from '../../model/PlayMode';
import { Song } from '../../model/Song';
import { WebDavStreamSource } from '../../service/webdav/WebDavStreamSource';
import { pickShuffleStartIndex } from '../LibraryShuffle';
import { OnlinePlaybackQueue } from '../OnlinePlaybackQueue';

/** 在线播放所需的音频输出端口。 */
export interface OnlinePlaybackAudio {
  setFavoriteState: (favorite: boolean) => void;
  loadOnline: (song: Song, source: WebDavStreamSource, autoPlay: boolean,
    startPosition: number) => Promise<void>;
  stop: () => Promise<void>;
  invalidatePlayerCallbacks: () => void;
}

/** 在线播放所需的临时封面缓存端口。 */
export interface OnlinePlaybackCoverCache {
  saveOnlineCover: (id: string, pixelMap: image.PixelMap) => Promise<string>;
}

export interface OnlinePlaybackHost {
  showToast: (message: string, durationMs?: number) => void;
  getPlayMode: () => PlayModeType;
  getOnlineSong: () => Song | undefined;
  setOnlineSongState: (song: Song | undefined) => void;
  bumpOnlineQueueVersion: () => void;
  bumpBackgroundSongVersion: () => void;
  setCurrentIndex: (index: number) => void;
  setPlaying: (playing: boolean) => void;
  setPositionMs: (positionMs: number) => void;
  setDurationMs: (durationMs: number) => void;
  setSeeking: (seeking: boolean) => void;
  bumpCloudPlayRequestId: () => void;
  setQueueRemovedAt: (index: number) => void;
  resetPlayFailures: () => void;
  resetLyrics: () => void;
  loadLyrics: (song: Song, force: boolean) => Promise<void>;
  bumpCoverVersionNow: () => void;
  isNasSelfSignedTls: (connectionId: string) => boolean;
  resolveNasStreamSource: (connectionId: string, remotePath: string) => Promise<WebDavStreamSource | undefined>;
  isNonWifiConnected: () => Promise<boolean>;
}

/**
 * NAS/WebDAV 在线播放：在线队列导航、流地址解析与会话代际。
 *
 * 可观察状态（onlineSong/onlineQueueVersion/isPlaying/positionMs 等）仍在 PlayerViewModel，经 host 写入；
 * 在线队列实例与 VM 共享（VM 的预览/移除/入队仍直接读它）；本类只独占会话代际 onlineSessionToken。
 * 播放状态机的在线分支点（toggle/resume/next/previous/handleCompleted/handlePlayError）仍在 VM。
 */
export class OnlinePlaybackController {
  private cache: OnlinePlaybackCoverCache;
  private audio: OnlinePlaybackAudio;
  private host: OnlinePlaybackHost;
  private onlineQueue: OnlinePlaybackQueue;
  /** 在线会话代际：切歌/离开在线模式时递增，过期的流地址解析结果直接丢弃。 */
  private onlineSessionToken: number = 0;

  constructor(cache: OnlinePlaybackCoverCache, audio: OnlinePlaybackAudio, onlineQueue: OnlinePlaybackQueue,
    host: OnlinePlaybackHost) {
    this.cache = cache;
    this.audio = audio;
    this.onlineQueue = onlineQueue;
    this.host = host;
  }

  /** 全部播放 NAS 在线目录：随机模式从随机一首在线歌曲开始。 */
  playNasOnlineAll(songs: Song[]): boolean {
    if (songs.length === 0) {
      return false;
    }
    let startId: string = songs[0].id;
    if (this.host.getPlayMode() === PlayModeType.SHUFFLE) {
      const playable: boolean[] = [];
      for (let i = 0; i < songs.length; i++) {
        playable.push(songs[i].onlineOnly);
      }
      const pick: number = pickShuffleStartIndex(playable, Math.random());
      if (pick >= 0) {
        startId = songs[pick].id;
      }
    }
    return this.playNasOnline(songs, startId);
  }

  /** NAS 远端在线播放：队列来自当前可见目录，只保留音频。 */
  playNasOnline(songs: Song[], startId: string): boolean {
    let target: Song | undefined = undefined;
    for (let i = 0; i < songs.length; i++) {
      if (songs[i].id === startId) {
        target = songs[i];
        break;
      }
    }
    if (target === undefined) {
      this.host.showToast(I18n.t('online_playback_unavailable'), TOAST_DEFAULT_MS);
      return false;
    }
    if (this.host.isNasSelfSignedTls(target.remoteConnectionId)) {
      this.host.showToast(I18n.t('webdav_stream_self_signed_unsupported'), TOAST_DEFAULT_MS);
      return false;
    }
    if (!this.onlineQueue.setSongs(songs, startId)) {
      this.host.showToast(I18n.t('online_playback_unavailable'), TOAST_DEFAULT_MS);
      return false;
    }
    const current: Song | undefined = this.onlineQueue.current();
    if (current === undefined) {
      this.host.showToast(I18n.t('online_playback_unavailable'), TOAST_DEFAULT_MS);
      return false;
    }
    this.host.bumpCloudPlayRequestId();
    this.host.setQueueRemovedAt(-1);
    this.host.resetPlayFailures();
    this.host.setCurrentIndex(-1);
    this.prepareOnlineSong(current);
    this.host.resetLyrics();
    this.audio.setFavoriteState(false);
    void this.startOnlineTarget(current, 0);
    return true;
  }

  isOnlinePlayback(): boolean {
    return this.host.getOnlineSong() !== undefined;
  }

  /** 保存 NAS 在线条目封面；仅落缓存文件，不写入本地封面索引。 */
  async saveOnlineCover(songId: string, pixelMap: image.PixelMap): Promise<string> {
    return await this.cache.saveOnlineCover(songId, pixelMap);
  }

  /** 在线元数据补全封面后刷新使用封面的可见组件。 */
  notifyOnlineCoverChanged(): void {
    this.host.bumpCoverVersionNow();
  }

  private setOnlineSong(song: Song): void {
    this.host.setOnlineSongState(song);
    this.host.bumpOnlineQueueVersion();
    this.host.bumpBackgroundSongVersion();
  }

  /** 切换在线曲目前同步重置可观察播放状态，保证切歌瞬间进度归零且不沿用旧曲时长。 */
  private prepareOnlineSong(song: Song): void {
    this.setOnlineSong(song);
    this.host.setPlaying(true);
    this.host.setPositionMs(0);
    this.host.setDurationMs(0);
    this.host.setSeeking(false);
  }

  /** 切到指定在线曲目：重置状态、重载歌词并异步解析、加载新流。 */
  private activateOnlineSong(song: Song): void {
    this.prepareOnlineSong(song);
    void this.host.loadLyrics(song, false);
    this.audio.setFavoriteState(false);
    void this.startOnlineTarget(song, 0);
  }

  async startOnlineTarget(song: Song, startPosition: number): Promise<void> {
    // 先同步作废旧播放器回调，避免异步解析期间旧曲 timeUpdate 写入新曲进度（新曲时长就绪后会错位）。
    this.audio.invalidatePlayerCallbacks();
    const token: number = ++this.onlineSessionToken;
    const source: WebDavStreamSource | undefined =
      await this.host.resolveNasStreamSource(song.remoteConnectionId, song.sourcePath);
    const onlineSong: Song | undefined = this.host.getOnlineSong();
    if (token !== this.onlineSessionToken || onlineSong === undefined ||
      onlineSong.id !== song.id) {
      return;
    }
    if (source === undefined || source.url.length === 0) {
      this.host.setPlaying(false);
      this.host.showToast(I18n.t('online_playback_unavailable'), TOAST_DEFAULT_MS);
      return;
    }
    if (source.allowSelfSigned && source.url.startsWith('https://')) {
      this.host.setPlaying(false);
      this.host.showToast(I18n.t('webdav_stream_self_signed_unsupported'), TOAST_DEFAULT_MS);
      return;
    }
    this.warnMobileDataIfNeeded(song.id);
    this.audio.setFavoriteState(false);
    await this.audio.loadOnline(song, source, true, startPosition);
  }

  private warnMobileDataIfNeeded(songId: string): void {
    const session: number = this.onlineSessionToken;
    this.host.isNonWifiConnected().then((nonWifi: boolean): void => {
      if (!nonWifi || session !== this.onlineSessionToken) {
        return;
      }
      const online: Song | undefined = this.host.getOnlineSong();
      if (online === undefined || online.id !== songId) {
        return;
      }
      this.host.showToast(I18n.t('online_playback_mobile_data_warning'), TOAST_DEFAULT_MS);
    }).catch((): void => { // silent-ok: 网络类型提示失败不影响在线播放
    });
  }

  playOnlineIndex(index: number): void {
    const song: Song | undefined = this.onlineQueue.setIndex(index);
    if (song === undefined) {
      return;
    }
    this.activateOnlineSong(song);
  }

  nextOnline(): boolean {
    const next: Song | undefined = this.onlineQueue.next(this.host.getPlayMode());
    if (next === undefined) {
      return false;
    }
    this.activateOnlineSong(next);
    return true;
  }

  previousOnline(): boolean {
    const previous: Song | undefined = this.onlineQueue.previous(this.host.getPlayMode());
    if (previous === undefined) {
      return false;
    }
    this.activateOnlineSong(previous);
    return true;
  }

  leaveOnlineMode(): void {
    this.onlineSessionToken++;
    this.host.setOnlineSongState(undefined);
    this.onlineQueue.clear();
    this.host.bumpOnlineQueueVersion();
  }

  /** 删除当前在线播放所属 NAS 连接：停止音频、清空在线状态并丢弃在途流地址解析。 */
  async stopForRemovedConnection(connectionId: string): Promise<boolean> {
    const current: Song | undefined = this.host.getOnlineSong();
    if (current === undefined || current.remoteConnectionId !== connectionId) {
      return false;
    }
    this.onlineSessionToken++;
    this.host.setCurrentIndex(-1);
    this.host.setOnlineSongState(undefined);
    this.onlineQueue.clear();
    this.host.bumpOnlineQueueVersion();
    this.host.bumpBackgroundSongVersion();
    this.host.bumpCloudPlayRequestId();
    this.host.setPlaying(false);
    this.host.setPositionMs(0);
    this.host.setDurationMs(0);
    this.host.setSeeking(false);
    this.host.resetPlayFailures();
    this.host.resetLyrics();
    await this.audio.stop();
    return true;
  }
}
