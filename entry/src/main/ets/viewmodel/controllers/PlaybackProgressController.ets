import { Logger } from '../../common/Logger';
import { SettingsAccess } from '../../common/SettingsAccess';
import { Song } from '../../model/Song';

const PLAY_COUNT_COMPLETE_RATIO: number = 0.75;
const PLAY_TICK_MAX_DELTA_MS: number = 1500;

/** 播放进度持久化与播放计数所需的宿主状态读写口。 */
export interface PlaybackProgressHost {
  isOnlinePlayback: () => boolean;
  currentLocalSong: () => Song | undefined;
  isPlaying: () => boolean;
  getPositionMs: () => number;
  getDurationMs: () => number;
  isPlayCounted: () => boolean;
  resetPlayCounted: () => void;
  recordPlay: (songId: string) => boolean;
  markRecentPlay: (songId: string) => void;
}

/**
 * 播放进度持久化与播放次数累计（实际播放达 75% 记一次）。
 * 当前歌曲位置仍由 PlayerViewModel 提供，统计落盘仍由 PlayStatsController 负责。
 */
export class PlaybackProgressController {
  private settings: SettingsAccess;
  private host: PlaybackProgressHost;
  private listenedMs: number = 0;
  private lastTickMs: number = -1;
  private lastSavedSongId: string = '';
  private lastSavedPositionMs: number = -1;

  constructor(settings: SettingsAccess, host: PlaybackProgressHost) {
    this.settings = settings;
    this.host = host;
  }

  /** 写入上次播放歌曲与进度；在线播放不写入。 */
  saveProgress(): void {
    if (this.host.isOnlinePlayback()) {
      return;
    }
    const song: Song | undefined = this.host.currentLocalSong();
    if (song === undefined) {
      return;
    }
    const positionMs: number = this.host.getPositionMs();
    const songChanged: boolean = song.id !== this.lastSavedSongId;
    if (songChanged || this.settings.getString('lastSongId', '') !== song.id) {
      this.settings.putString('lastSongId', song.id);
      this.lastSavedSongId = song.id;
    }
    if (songChanged || positionMs !== this.lastSavedPositionMs) {
      this.settings.putNumber('lastPosition', positionMs);
      this.lastSavedPositionMs = positionMs;
    }
  }

  /** 自然播完：界面停留在末尾，但记住下次从头开始。 */
  saveProgressAtStart(): void {
    if (this.host.isOnlinePlayback()) {
      return;
    }
    const song: Song | undefined = this.host.currentLocalSong();
    if (song === undefined) {
      return;
    }
    if (song.id !== this.lastSavedSongId ||
      this.settings.getString('lastSongId', '') !== song.id) {
      this.settings.putString('lastSongId', song.id);
      this.lastSavedSongId = song.id;
    }
    if (this.lastSavedPositionMs !== 0) {
      this.settings.putNumber('lastPosition', 0);
      this.lastSavedPositionMs = 0;
    }
  }

  /** 切歌或重新开始：清零本首累计时间与已计数状态，并记录最近播放时间。 */
  resetForSong(songId: string): void {
    this.listenedMs = 0;
    this.host.resetPlayCounted();
    this.lastTickMs = -1;
    this.host.markRecentPlay(songId);
  }

  /** 停止播放时重置 tick 基准，避免暂停期间累计时间。 */
  onPlayingStopped(): void {
    this.lastTickMs = -1;
  }

  /** 只累计真实播放推进的时间；拖动进度造成的大跳跃不计入。 */
  accumulate(timeMs: number): void {
    if (!this.host.isPlaying() || this.host.isPlayCounted()) {
      this.lastTickMs = timeMs;
      return;
    }
    const delta: number = timeMs - this.lastTickMs;
    if (this.lastTickMs >= 0 && delta > 0 && delta <= PLAY_TICK_MAX_DELTA_MS) {
      this.listenedMs += delta;
    }
    this.lastTickMs = timeMs;
    const song: Song | undefined = this.host.currentLocalSong();
    if (song === undefined) {
      return;
    }
    const total: number = this.effectiveDurationMs(song);
    if (total > 0 && this.listenedMs >= total * PLAY_COUNT_COMPLETE_RATIO) {
      this.recordPlay(song.id);
    }
  }

  /** 自然播放结束时兜底判定，避免最后一次 timeUpdate 未达到阈值。 */
  finalize(): void {
    if (this.host.isOnlinePlayback()) {
      return;
    }
    const song: Song | undefined = this.host.currentLocalSong();
    if (song === undefined || this.host.isPlayCounted()) {
      return;
    }
    const total: number = this.effectiveDurationMs(song);
    if (total > 0 && this.listenedMs >= total * PLAY_COUNT_COMPLETE_RATIO) {
      this.recordPlay(song.id);
    }
  }

  private effectiveDurationMs(song: Song): number {
    const durationMs: number = this.host.getDurationMs();
    return durationMs > 0 ? durationMs : song.durationMs;
  }

  private recordPlay(songId: string): void {
    if (this.host.recordPlay(songId)) {
      Logger.info('Stats', `counted ${songId} after ${this.listenedMs}ms`);
    }
  }
}
