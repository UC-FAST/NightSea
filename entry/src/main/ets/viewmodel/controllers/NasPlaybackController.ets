import { image } from '@kit.ImageKit';
import { I18n } from '../../common/I18n';
import { TOAST_DEFAULT_MS } from '../../common/UiTiming';
import { PlayModeType } from '../../model/PlayMode';
import { Song } from '../../model/Song';
import { NasStreamSource } from '../../service/nas/NasStreamSource';
import { pickShuffleStartIndex } from '../LibraryShuffle';
import { NasPlaybackQueue } from '../NasPlaybackQueue';

/** 在线播放所需的音频输出端口。 */
export interface NasPlaybackAudio {
  setFavoriteState: (favorite: boolean) => void;
  loadNasStream: (song: Song, source: NasStreamSource, autoPlay: boolean,
    startPosition: number) => Promise<void>;
  stop: () => Promise<void>;
  invalidatePlayerCallbacks: () => void;
}

/** 在线播放所需的临时封面缓存端口。 */
export interface NasPlaybackCoverCache {
  saveNasCover: (id: string, pixelMap: image.PixelMap) => Promise<string>;
}

export interface NasPlaybackHost {
  showToast: (message: string, durationMs?: number) => void;
  getPlayMode: () => PlayModeType;
  getNasSong: () => Song | undefined;
  setNasSongState: (song: Song | undefined) => void;
  bumpNasQueueVersion: () => void;
  bumpBackgroundSongVersion: () => void;
  setCurrentIndex: (index: number) => void;
  setPlaying: (playing: boolean) => void;
  setPositionMs: (positionMs: number) => void;
  setDurationMs: (durationMs: number) => void;
  setSeeking: (seeking: boolean) => void;
  bumpPlayRequestGeneration: () => void;
  notifyPlaybackStarted: () => void;
  setQueueRemovedAt: (index: number) => void;
  resetPlayFailures: () => void;
  resetLyrics: () => void;
  loadLyrics: (song: Song, force: boolean) => Promise<void>;
  bumpCoverVersionNow: () => void;
  isNasSelfSignedTls: (connectionId: string) => boolean;
  resolveNasStreamSource: (connectionId: string, remotePath: string) => Promise<NasStreamSource | undefined>;
  isNonWifiConnected: () => Promise<boolean>;
}

/**
 * NAS（WebDAV/SMB/DLNA）在线播放：在线队列导航、流地址解析与会话代际。
 *
 * 可观察状态（nasSong/nasQueueVersion/isPlaying/positionMs 等）仍在 PlayerViewModel，经 host 写入；
 * 在线队列实例与 VM 共享（VM 的预览/移除/入队仍直接读它）；本类只独占会话代际 nasSessionToken。
 * 播放状态机的在线分支点（toggle/resume/next/previous/handleCompleted/handlePlayError）仍在 VM。
 */
export class NasPlaybackController {
  private cache: NasPlaybackCoverCache;
  private audio: NasPlaybackAudio;
  private host: NasPlaybackHost;
  private nasQueue: NasPlaybackQueue;
  /** 在线会话代际：切歌/离开在线模式时递增，过期的流地址解析结果直接丢弃。 */
  private nasSessionToken: number = 0;
  private activeSource: NasStreamSource | undefined = undefined;

  constructor(cache: NasPlaybackCoverCache, audio: NasPlaybackAudio, nasQueue: NasPlaybackQueue,
    host: NasPlaybackHost) {
    this.cache = cache;
    this.audio = audio;
    this.nasQueue = nasQueue;
    this.host = host;
  }

  /** 全部播放 NAS 在线目录：随机模式从随机一首在线歌曲开始。 */
  playNasAll(songs: Song[]): boolean {
    if (songs.length === 0) {
      return false;
    }
    let startId: string = songs[0].id;
    if (this.host.getPlayMode() === PlayModeType.SHUFFLE) {
      const playable: boolean[] = [];
      for (let i = 0; i < songs.length; i++) {
        playable.push(songs[i].remoteOnly);
      }
      const pick: number = pickShuffleStartIndex(playable, Math.random());
      if (pick >= 0) {
        startId = songs[pick].id;
      }
    }
    return this.playNasQueue(songs, startId);
  }

  /** NAS 远端在线播放：队列来自当前可见目录，只保留音频。 */
  playNasQueue(songs: Song[], startId: string): boolean {
    let target: Song | undefined = undefined;
    for (let i = 0; i < songs.length; i++) {
      if (songs[i].id === startId) {
        target = songs[i];
        break;
      }
    }
    if (target === undefined) {
      this.host.showToast(I18n.t('nas_playback_unavailable'), TOAST_DEFAULT_MS);
      return false;
    }
    if (this.host.isNasSelfSignedTls(target.remoteConnectionId)) {
      this.host.showToast(I18n.t('nas_stream_self_signed_unsupported'), TOAST_DEFAULT_MS);
      return false;
    }
    if (!this.nasQueue.setSongs(songs, startId)) {
      this.host.showToast(I18n.t('nas_playback_unavailable'), TOAST_DEFAULT_MS);
      return false;
    }
    const current: Song | undefined = this.nasQueue.current();
    if (current === undefined) {
      this.host.showToast(I18n.t('nas_playback_unavailable'), TOAST_DEFAULT_MS);
      return false;
    }
    this.host.bumpPlayRequestGeneration();
    this.host.setQueueRemovedAt(-1);
    this.host.resetPlayFailures();
    this.host.setCurrentIndex(-1);
    this.prepareNasSong(current);
    this.host.resetLyrics();
    this.audio.setFavoriteState(false);
    void this.startNasTarget(current, 0);
    return true;
  }

  /** 应用接续目标端恢复在线播放：单曲在线队列，按源端进度/暂停态恢复流。 */
  restoreNasPlayback(song: Song, positionMs: number, playing: boolean): void {
    this.host.bumpPlayRequestGeneration();
    this.host.setQueueRemovedAt(-1);
    this.host.resetPlayFailures();
    this.host.setCurrentIndex(-1);
    if (!this.nasQueue.setSongs([song], song.id)) {
      this.host.showToast(I18n.t('nas_playback_unavailable'), TOAST_DEFAULT_MS);
      return;
    }
    this.setNasSong(song);
    this.host.setPlaying(playing);
    this.host.setPositionMs(Math.max(0, positionMs));
    this.host.setDurationMs(song.durationMs);
    this.host.setSeeking(false);
    this.host.resetLyrics();
    this.host.notifyPlaybackStarted();
    this.audio.setFavoriteState(false);
    void this.host.loadLyrics(song, false);
    void this.startNasTarget(song, Math.max(0, positionMs), playing);
  }

  isNasPlayback(): boolean {
    return this.host.getNasSong() !== undefined;
  }

  /** 保存 NAS 在线条目封面；仅落缓存文件，不写入本地封面索引。 */
  async saveNasCover(songId: string, pixelMap: image.PixelMap): Promise<string> {
    return await this.cache.saveNasCover(songId, pixelMap);
  }

  /** 在线元数据补全封面后刷新使用封面的可见组件。 */
  notifyNasCoverChanged(): void {
    this.host.bumpCoverVersionNow();
  }

  private setNasSong(song: Song): void {
    this.host.setNasSongState(song);
    this.host.bumpNasQueueVersion();
    this.host.bumpBackgroundSongVersion();
  }

  /** 切换在线曲目前同步重置可观察播放状态，保证切歌瞬间进度归零且不沿用旧曲时长。 */
  private prepareNasSong(song: Song): void {
    this.setNasSong(song);
    this.host.setPlaying(true);
    this.host.setPositionMs(0);
    this.host.setDurationMs(0);
    this.host.setSeeking(false);
  }

  /** 切到指定在线曲目：重置状态、重载歌词并异步解析、加载新流。 */
  private activateNasSong(song: Song): void {
    this.prepareNasSong(song);
    void this.host.loadLyrics(song, false);
    this.audio.setFavoriteState(false);
    void this.startNasTarget(song, 0);
  }

  private releaseSource(source: NasStreamSource | undefined): void {
    if (source !== undefined && source.releaseStream !== undefined) {
      source.releaseStream();
    }
  }

  private releaseActiveSource(): void {
    const active: NasStreamSource | undefined = this.activeSource;
    this.activeSource = undefined;
    this.releaseSource(active);
  }

  async startNasTarget(song: Song, startPosition: number, autoPlay: boolean = true): Promise<void> {
    // 先同步作废旧播放器回调，避免异步解析期间旧曲 timeUpdate 写入新曲进度（新曲时长就绪后会错位）。
    this.audio.invalidatePlayerCallbacks();
    const token: number = ++this.nasSessionToken;
    this.releaseActiveSource();
    let source: NasStreamSource | undefined = undefined;
    try {
      source = await this.host.resolveNasStreamSource(song.remoteConnectionId, song.sourcePath);
    } catch (err) {
      source = undefined;
    }
    const nasSong: Song | undefined = this.host.getNasSong();
    if (token !== this.nasSessionToken || nasSong === undefined ||
      nasSong.id !== song.id) {
      this.releaseSource(source);
      return;
    }
    if (source === undefined || source.url.length === 0) {
      this.releaseSource(source);
      this.host.setPlaying(false);
      this.host.showToast(I18n.t('nas_playback_unavailable'), TOAST_DEFAULT_MS);
      return;
    }
    if (source.allowSelfSigned && source.url.startsWith('https://')) {
      this.releaseSource(source);
      this.host.setPlaying(false);
      this.host.showToast(I18n.t('nas_stream_self_signed_unsupported'), TOAST_DEFAULT_MS);
      return;
    }
    this.warnMobileDataIfNeeded(song.id);
    this.audio.setFavoriteState(false);
    this.activeSource = source;
    if (autoPlay) {
      this.host.notifyPlaybackStarted();
    }
    await this.audio.loadNasStream(song, source, autoPlay, startPosition);
  }

  private warnMobileDataIfNeeded(songId: string): void {
    const session: number = this.nasSessionToken;
    this.host.isNonWifiConnected().then((nonWifi: boolean): void => {
      if (!nonWifi || session !== this.nasSessionToken) {
        return;
      }
      const online: Song | undefined = this.host.getNasSong();
      if (online === undefined || online.id !== songId) {
        return;
      }
      this.host.showToast(I18n.t('nas_playback_mobile_data_warning'), TOAST_DEFAULT_MS);
    }).catch((): void => { // silent-ok: 网络类型提示失败不影响在线播放
    });
  }

  playNasIndex(index: number): void {
    const song: Song | undefined = this.nasQueue.setIndex(index);
    if (song === undefined) {
      return;
    }
    this.activateNasSong(song);
  }

  nextNasSong(): boolean {
    const next: Song | undefined = this.nasQueue.next(this.host.getPlayMode());
    if (next === undefined) {
      return false;
    }
    this.activateNasSong(next);
    return true;
  }

  previousNasSong(): boolean {
    const previous: Song | undefined = this.nasQueue.previous(this.host.getPlayMode());
    if (previous === undefined) {
      return false;
    }
    this.activateNasSong(previous);
    return true;
  }

  leaveNasMode(): void {
    this.nasSessionToken++;
    this.releaseActiveSource();
    this.host.setNasSongState(undefined);
    this.nasQueue.clear();
    this.host.bumpNasQueueVersion();
  }

  /** 删除当前在线播放所属 NAS 连接：停止音频、清空在线状态并丢弃在途流地址解析。 */
  async stopForRemovedConnection(connectionId: string): Promise<boolean> {
    const current: Song | undefined = this.host.getNasSong();
    if (current === undefined || current.remoteConnectionId !== connectionId) {
      return false;
    }
    this.nasSessionToken++;
    this.releaseActiveSource();
    this.host.setCurrentIndex(-1);
    this.host.setNasSongState(undefined);
    this.nasQueue.clear();
    this.host.bumpNasQueueVersion();
    this.host.bumpBackgroundSongVersion();
    this.host.bumpPlayRequestGeneration();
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
