import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { I18n } from '../../common/I18n';
import { PROGRESS_RESTORE_GUARD_MS } from '../../common/PlaybackTiming';
import { TOAST_LONG_MS } from '../../common/UiTiming';
import { Song } from '../../model/Song';
import { ContinuationSnapshot, normalizeContinuationPlaybackSpeed } from '../../model/ContinuationSnapshot';
import { NasConnection } from '../../model/NasConnection';
import { AccountService } from '../../service/AccountService';
import { NasProbeOutcome } from '../../service/nas/NasConnectionProbe';
import { ContinuationAuthPromptState } from '../ContinuationAuthPromptState';
import { ContinuationMatcher } from './ContinuationMatcher';
import { fillNasSnapshotFields } from './ContinuationNasRules';
import { NasContinuationRestorer } from './NasContinuationRestorer';
import { BlocklistController } from './BlocklistController';
import { CloudAudioController } from './CloudAudioController';
import { CloudLibraryController } from './CloudLibraryController';

export interface ContinuationHost {
  isInitialized: () => boolean;
  currentSong: () => Song | undefined;
  getPositionMs: () => number;
  getPlaybackSpeed: () => number;
  isPlaying: () => boolean;
  pause: () => void;
  saveProgress: () => void;
  indexOfId: (id: string) => number;
  songAt: (index: number) => Song;
  restorePlayback: (index: number, song: Song, positionMs: number, playing: boolean,
    speed: number) => void;
  hasUiContext: () => boolean;
  showToast: (message: string, durationMs: number) => void;
  nasConnections: () => NasConnection[];
  refreshNasBrowseConnections: () => NasConnection[];
  probeNasConnection: (connectionId: string) => Promise<NasProbeOutcome>;
  saveNasCredential: (connection: NasConnection, username: string,
    password: string) => Promise<NasConnection | undefined>;
  restoreNasPlayback: (song: Song, positionMs: number, playing: boolean, speed: number) => void;
}

/** 应用接续：生成/恢复快照，处理云端下载与失败提示。 */
export class ContinuationController {
  private host: ContinuationHost;
  private matcher: ContinuationMatcher;
  private blocklist: BlocklistController;
  private cloudAudio: CloudAudioController;
  private cloudLibrary: CloudLibraryController;
  private pending: ContinuationSnapshot | undefined = undefined;
  private pendingToast: string = '';
  private pendingToastDuration: number = TOAST_LONG_MS;
  private restoreToken: number = 0;
  private nasRestorer: NasContinuationRestorer;

  constructor(host: ContinuationHost, matcher: ContinuationMatcher,
    blocklist: BlocklistController, cloudAudio: CloudAudioController,
    cloudLibrary: CloudLibraryController, authPrompt: ContinuationAuthPromptState) {
    this.host = host;
    this.matcher = matcher;
    this.blocklist = blocklist;
    this.cloudAudio = cloudAudio;
    this.cloudLibrary = cloudLibrary;
    this.nasRestorer = new NasContinuationRestorer({
      isInitialized: (): boolean => this.host.isInitialized(),
      nasConnections: (): NasConnection[] => this.host.nasConnections(),
      refreshNasBrowseConnections: (): NasConnection[] => this.host.refreshNasBrowseConnections(),
      probeNasConnection: (connectionId: string): Promise<NasProbeOutcome> =>
        this.host.probeNasConnection(connectionId),
      saveNasCredential: (connection: NasConnection, username: string, password: string):
        Promise<NasConnection | undefined> =>
        this.host.saveNasCredential(connection, username, password),
      restoreNasPlayback: (song: Song, positionMs: number, playing: boolean, speed: number): void => {
        this.host.restoreNasPlayback(song, positionMs, playing, speed);
      },
      notify: (message: string): void => {
        this.queueToast(message, TOAST_LONG_MS);
      }
    }, authPrompt);
  }

  /** 源端生成接续快照；无当前歌曲、尚未初始化或在线连接不可接续时返回 undefined。 */
  createSnapshot(): ContinuationSnapshot | undefined {
    const song: Song | undefined = this.host.currentSong();
    if (!this.host.isInitialized() || song === undefined) {
      return undefined;
    }
    const snapshot: ContinuationSnapshot = new ContinuationSnapshot();
    snapshot.songId = song.id;
    snapshot.contentHash = song.contentHash;
    snapshot.sourcePath = song.sourcePath;
    snapshot.title = song.title;
    snapshot.artist = song.artist;
    snapshot.album = song.album;
    snapshot.durationMs = song.durationMs;
    snapshot.size = song.size;
    if (song.remoteOnly) {
      const connection: NasConnection | undefined =
        this.findNasConnectionById(song.remoteConnectionId);
      if (connection === undefined || !fillNasSnapshotFields(snapshot, song, connection)) {
        return undefined;
      }
    }
    let position: number = Math.max(0, this.host.getPositionMs());
    if (snapshot.durationMs > 0) {
      position = Math.min(position, snapshot.durationMs);
      // 接近结尾时从头开始，与启动恢复逻辑保持一致，避免目标端立刻播完
      if (position >= snapshot.durationMs - PROGRESS_RESTORE_GUARD_MS) {
        position = 0;
      }
    }
    snapshot.positionMs = position;
    snapshot.playing = this.host.isPlaying();
    snapshot.playbackSpeed = this.host.getPlaybackSpeed();
    return snapshot;
  }

  /** 源端迁移前暂停并保存进度，避免目标设备接续后双端同时出声。 */
  pauseForContinuation(): void {
    if (!this.host.isInitialized()) {
      return;
    }
    this.host.pause();
    this.host.saveProgress();
  }

  /**
   * 目标端恢复接续：NAS 在线播放走连接匹配与在线流恢复；本地命中直接恢复；
   * cloudOnly 下载后恢复；本地无条目且账号已登录时，从云端候选回退匹配。
   */
  apply(snapshot: ContinuationSnapshot): void {
    if (!this.host.isInitialized()) {
      this.pending = snapshot;
      return;
    }
    if (snapshot.remoteOnly) {
      this.restoreToken++;
      this.nasRestorer.apply(snapshot);
      return;
    }
    this.nasRestorer.cancel();
    this.startRestore(snapshot).catch((err: BusinessError) => {
      Logger.warn('Continue', `restore failed: ${err.message}`);
    });
  }

  private findNasConnectionById(connectionId: string): NasConnection | undefined {
    if (connectionId.length === 0) {
      return undefined;
    }
    const connections: NasConnection[] = this.host.nasConnections();
    for (let i = 0; i < connections.length; i++) {
      if (connections[i].id === connectionId) {
        return connections[i];
      }
    }
    return undefined;
  }

  flushPending(): void {
    const pending: ContinuationSnapshot | undefined = this.pending;
    if (pending === undefined) {
      return;
    }
    this.pending = undefined;
    this.apply(pending);
  }

  /** 无 UI 上下文时暂存 Toast，UI 就绪后按原时长补显；有 UI 上下文时立即显示。 */
  queueToast(message: string, durationMs: number): void {
    if (message.length === 0) {
      return;
    }
    this.pendingToast = message;
    this.pendingToastDuration = durationMs;
    this.flushToast();
  }

  flushToast(): void {
    if (this.pendingToast.length === 0 || !this.host.hasUiContext()) {
      return;
    }
    const message: string = this.pendingToast;
    const duration: number = this.pendingToastDuration;
    this.pendingToast = '';
    this.pendingToastDuration = TOAST_LONG_MS;
    this.host.showToast(message, duration);
  }

  private async startRestore(snapshot: ContinuationSnapshot): Promise<void> {
    const token: number = ++this.restoreToken;
    const song: Song | undefined = await this.resolveSong(snapshot);
    if (token !== this.restoreToken || !this.host.isInitialized()) {
      return;
    }
    if (song === undefined) {
      this.notifyMissing(snapshot);
      return;
    }
    if (this.blocklist.isBlocklisted(song.id)) {
      Logger.info('Continue', `skip blocked song: ${song.id}`);
      this.notifyMissing(snapshot);
      return;
    }
    if (song.cloudOnly) {
      if (!AccountService.load().isLoggedIn()) {
        Logger.info('Continue', `skip cloud-only song without account: ${song.id}`);
        return;
      }
      Logger.info('Continue', `download cloud-only song for continuation: ${song.id}`);
      // 严格复用现有下载入口：仅 Wi-Fi 偏好开启且非 Wi-Fi 时会在此返回 false 并提示。
      const downloaded: boolean = await this.cloudAudio.ensureCloudSongDownloaded(song.id, true);
      if (token !== this.restoreToken || !this.host.isInitialized()) {
        return;
      }
      if (!downloaded) {
        return;
      }
      const index: number = this.host.indexOfId(song.id);
      if (index < 0) {
        this.notifyMissing(snapshot);
        return;
      }
      this.restoreAt(index, this.host.songAt(index), snapshot);
      return;
    }
    const localIndex: number = this.host.indexOfId(song.id);
    if (localIndex < 0) {
      this.notifyMissing(snapshot);
      return;
    }
    this.restoreAt(localIndex, song, snapshot);
  }

  /** 本地优先；未命中时在账号已登录的前提下回退到云端候选。 */
  private async resolveSong(snapshot: ContinuationSnapshot): Promise<Song | undefined> {
    const local: Song | undefined = this.matcher.resolve(snapshot);
    if (local !== undefined) {
      return local;
    }
    if (!AccountService.load().isLoggedIn()) {
      return undefined;
    }
    const candidates: Song[] = await this.cloudLibrary.loadContinuationCandidates();
    const cloudSong: Song | undefined = this.matcher.resolveIn(snapshot, candidates);
    if (cloudSong === undefined) {
      return undefined;
    }
    Logger.info('Continue', `resolved cloud candidate: ${cloudSong.title}`);
    return this.cloudLibrary.getOrInsertContinuationSongEntry(cloudSong);
  }

  private restoreAt(index: number, song: Song, snapshot: ContinuationSnapshot): void {
    if (song.cloudOnly) {
      Logger.warn('Continue', `skip cloud-only song without download: ${song.id}`);
      return;
    }
    let position: number = Math.max(0, snapshot.positionMs);
    if (song.durationMs > 0) {
      position = Math.min(position, song.durationMs);
      if (position >= song.durationMs - PROGRESS_RESTORE_GUARD_MS) {
        position = 0;
      }
    }
    const speed: number = normalizeContinuationPlaybackSpeed(snapshot.playbackSpeed);
    this.host.restorePlayback(index, song, position, snapshot.playing, speed);
    Logger.info('Continue',
      `restored ${song.id} at ${position}ms playing=${snapshot.playing} speed=${speed}`);
  }

  private notifyMissing(snapshot: ContinuationSnapshot): void {
    Logger.warn('Continue', `song not found: id=${snapshot.songId} size=${snapshot.size} ` +
      `duration=${snapshot.durationMs} title=${snapshot.title}`);
    this.queueToast(I18n.t('continue_song_missing', I18n.displaySongTitle(snapshot.title)),
      TOAST_LONG_MS);
  }
}
