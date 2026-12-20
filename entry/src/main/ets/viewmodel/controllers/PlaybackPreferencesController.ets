import { BusinessError } from '@kit.BasicServicesKit';
import { I18n } from '../../common/I18n';
import { Logger } from '../../common/Logger';
import { noteFailure } from '../../common/BackgroundFailure';
import { TOAST_DEFAULT_MS, TOAST_SHORT_MS } from '../../common/UiTiming';
import { normalizeContinuationPlaybackSpeed } from '../../model/ContinuationSnapshot';
import { clampLoudnessTarget, loudnessModeTarget } from '../../model/LoudnessTarget';
import { isPlaybackSpeedSupported } from '../../model/PlaybackSpeed';
import { nextPlayMode, PlayModeType, playModeKey } from '../../model/PlayMode';
import { Song } from '../../model/Song';
import { SettingsAccess } from '../../common/SettingsAccess';

export const DESKTOP_LYRIC_ENABLED_KEY: string = 'desktopLyricEnabled';
export const LYRICS_TRANSLATION_ENABLED_KEY: string = 'lyricsTranslationEnabled';
export const LYRICS_ROMAJI_ENABLED_KEY: string = 'lyricsRomajiEnabled';
export const PLAY_WITH_OTHER_APPS_KEY: string = 'playWithOtherApps';
export const PLAYBACK_SPEED_KEY: string = 'playbackSpeed';
export const VOLUME_BALANCE_TARGET_KEY: string = 'volumeBalanceTarget';

/** 播放偏好下发给音频服务的端口。 */
export interface PlaybackPreferencesAudio {
  setLoopMode: (mode: PlayModeType) => void;
  setSpeed: (speed: number) => void;
  setVolumeBalance: (enabled: boolean, song: Song | undefined, targetLufs: number) => void;
  setVolumeBalanceTarget: (targetLufs: number, song: Song | undefined) => void;
  setPlayWithOtherApps: (enabled: boolean) => void;
  setDesktopLyricEnabled: (enabled: boolean) => void;
  isDesktopLyricSupported: () => Promise<boolean | undefined>;
}

export interface PlaybackPreferencesHost {
  currentSong: () => Song | undefined;
  showToast: (message: string, durationMs?: number) => void;
  rebuildShuffleOrder: () => void;
  invalidateQueueShuffle: () => void;
  getPlayMode: () => PlayModeType;
  setPlayModeState: (mode: PlayModeType) => void;
  getPlaybackSpeed: () => number;
  setPlaybackSpeedState: (speed: number) => void;
  getVolumeBalance: () => boolean;
  setVolumeBalanceState: (enabled: boolean) => void;
  getVolumeBalanceTarget: () => number;
  setVolumeBalanceTargetState: (target: number) => void;
  getPlayWithOtherApps: () => boolean;
  setPlayWithOtherAppsState: (enabled: boolean) => void;
  getDesktopLyricEnabled: () => boolean;
  setDesktopLyricEnabledState: (enabled: boolean) => void;
  setDesktopLyricSupportedState: (supported: boolean) => void;
}

/**
 * 设置与播放偏好：响度平衡、倍速、播放模式、混音与桌面歌词开关的持久化与下发。
 * 可观察状态仍在 PlayerViewModel，经 host 读写；本类只保存非观察的内部标记。
 */
export class PlaybackPreferencesController {
  private settings: SettingsAccess;
  private audio: PlaybackPreferencesAudio;
  private host: PlaybackPreferencesHost;
  private desktopLyricSupportChecked: boolean = false;
  private desktopLyricUiListener: (() => void) | undefined = undefined;
  private disposed: boolean = false;

  constructor(settings: SettingsAccess, audio: PlaybackPreferencesAudio, host: PlaybackPreferencesHost) {
    this.settings = settings;
    this.audio = audio;
    this.host = host;
  }

  // ---------------- 播放模式 ----------------

  setPlayMode(mode: PlayModeType): void {
    this.host.setPlayModeState(mode);
    if (mode === PlayModeType.SHUFFLE) {
      this.host.rebuildShuffleOrder();
      this.host.invalidateQueueShuffle();
    }
    this.settings.putNumber('playMode', mode);
    this.audio.setLoopMode(mode);
    try {
      this.host.showToast(I18n.t(playModeKey(mode)), TOAST_SHORT_MS);
    }
    catch (err) {
      Logger.warn('Player', `mode toast failed: ${(err as BusinessError).message}`);
    }
  }

  cyclePlayMode(): void {
    this.setPlayMode(nextPlayMode(this.host.getPlayMode()));
  }

  /**
   * 播控中心循环模式按钮：
   * setTargetLoopMode 给出系统指定模式，直接应用；
   * setLoopMode 给出当前模式，由应用切到下一个。
   */
  applyLoopModeCommand(mode: PlayModeType, isTarget: boolean): void {
    if (isTarget) {
      if (mode !== this.host.getPlayMode()) {
        this.setPlayMode(mode);
      }
      return;
    }
    if (mode === this.host.getPlayMode()) {
      this.cyclePlayMode();
    }
    else {
      this.setPlayMode(mode);
    }
  }

  // ---------------- 倍速 ----------------

  /** 预埋倍速：仅接受七档固定值；全局持久化，后续 UI 直接调用。 */
  setPlaybackSpeed(speed: number): void {
    if (!isPlaybackSpeedSupported(speed)) {
      Logger.warn('Player', `unsupported playback speed=${speed}`);
      return;
    }
    if (this.host.getPlaybackSpeed() === speed) {
      return;
    }
    this.host.setPlaybackSpeedState(speed);
    this.settings.putNumber(PLAYBACK_SPEED_KEY, speed);
    this.audio.setSpeed(speed);
  }

  /** 接续恢复倍速：非法值回落默认档；同步 UI、持久化与音频服务（prepared 后生效）。 */
  applyContinuationPlaybackSpeed(speed: number): void {
    const restored: number = normalizeContinuationPlaybackSpeed(speed);
    this.host.setPlaybackSpeedState(restored);
    this.settings.putNumber(PLAYBACK_SPEED_KEY, restored);
    this.audio.setSpeed(restored);
  }

  // ---------------- 响度平衡 ----------------

  /** 设置页“平衡歌曲音量”开关：持久化并立即作用于当前歌曲。 */
  setVolumeBalance(enabled: boolean): void {
    if (this.host.getVolumeBalance() === enabled) {
      return;
    }
    this.host.setVolumeBalanceState(enabled);
    this.settings.putBoolean('volumeBalance', enabled);
    this.audio.setVolumeBalance(enabled, this.host.currentSong(), this.host.getVolumeBalanceTarget());
  }

  /** 响度目标档位：持久化；开启时立即按新目标重算当前歌曲。 */
  setVolumeBalanceTarget(targetLufs: number): void {
    const target: number = clampLoudnessTarget(targetLufs);
    if (this.host.getVolumeBalanceTarget() === target) {
      return;
    }
    this.host.setVolumeBalanceTargetState(target);
    this.settings.putNumber(VOLUME_BALANCE_TARGET_KEY, target);
    if (this.host.getVolumeBalance()) {
      this.audio.setVolumeBalanceTarget(target, this.host.currentSong());
    }
  }

  /** 下拉菜单：0=关闭；1/2/3=弱/标准/强。 */
  setVolumeBalanceMode(modeIndex: number): void {
    if (modeIndex <= 0) {
      this.setVolumeBalance(false);
      return;
    }
    const target: number | undefined = loudnessModeTarget(modeIndex);
    if (target === undefined) {
      return;
    }
    this.setVolumeBalanceTarget(target);
    this.setVolumeBalance(true);
  }

  // ---------------- 混音 ----------------

  /** 允许和其他应用同时播放：持久化并立即更新应用音频会话并发模式。 */
  setPlayWithOtherApps(enabled: boolean): void {
    if (this.host.getPlayWithOtherApps() === enabled) {
      return;
    }
    this.host.setPlayWithOtherAppsState(enabled);
    this.settings.putBoolean(PLAY_WITH_OTHER_APPS_KEY, enabled);
    this.audio.setPlayWithOtherApps(enabled);
  }

  // ---------------- 桌面歌词 ----------------

  /** 查询系统桌面歌词支持；不支持时关闭并隐藏设置项；失败下次设置页重试。 */
  ensureDesktopLyricSupport(): void {
    if (this.desktopLyricSupportChecked) {
      return;
    }
    this.audio.isDesktopLyricSupported().then((supported: boolean | undefined) => {
      if (supported === undefined || this.disposed) {
        return;
      }
      this.host.setDesktopLyricSupportedState(supported);
      this.desktopLyricSupportChecked = true;
      if (!supported && this.host.getDesktopLyricEnabled()) {
        this.setDesktopLyricEnabled(false);
      }
    }).catch((err: BusinessError) => {
      noteFailure('PlayerVM', 'desktop lyric support', err);
    });
  }

  setDesktopLyricEnabled(enabled: boolean): void {
    if (this.host.getDesktopLyricEnabled() !== enabled) {
      this.host.setDesktopLyricEnabledState(enabled);
      this.settings.putBoolean(DESKTOP_LYRIC_ENABLED_KEY, enabled);
      this.audio.setDesktopLyricEnabled(enabled);
    }
    this.notifyDesktopLyricUi();
  }

  /** 歌词菜单注册开关镜像回调；菜单关闭时传 undefined 注销。 */
  setDesktopLyricUiListener(listener: (() => void) | undefined): void {
    this.desktopLyricUiListener = listener;
  }

  /** release：注销 UI 监听并阻止迟到的异步支持查询写回。 */
  dispose(): void {
    this.disposed = true;
    this.desktopLyricUiListener = undefined;
    this.desktopLyricSupportChecked = false;
  }

  notifyDesktopLyricUi(): void {
    if (this.desktopLyricUiListener !== undefined) {
      this.desktopLyricUiListener();
    }
  }

  /** 系统侧 enabled 变化：同步开关并持久化；AudioService 已更新自身状态。 */
  syncDesktopLyricEnabledFromSystem(enabled: boolean): void {
    if (this.host.getDesktopLyricEnabled() === enabled) {
      return;
    }
    this.host.setDesktopLyricEnabledState(enabled);
    this.settings.putBoolean(DESKTOP_LYRIC_ENABLED_KEY, enabled);
    if (enabled) {
      this.host.setDesktopLyricSupportedState(true);
      this.desktopLyricSupportChecked = true;
    }
    this.notifyDesktopLyricUi();
  }

  /** AudioService 应用开关失败：回滚 UI/持久化，并提示用户重试。 */
  handleDesktopLyricApplyFailed(targetEnabled: boolean): void {
    if (this.host.getDesktopLyricEnabled() !== targetEnabled) {
      return;
    }
    this.host.setDesktopLyricEnabledState(!targetEnabled);
    this.settings.putBoolean(DESKTOP_LYRIC_ENABLED_KEY, !targetEnabled);
    this.host.showToast(I18n.t('desktop_lyrics_toggle_failed'), TOAST_DEFAULT_MS);
    this.notifyDesktopLyricUi();
  }
}
