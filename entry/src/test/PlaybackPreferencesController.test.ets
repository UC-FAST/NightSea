import { describe, expect, it } from '@ohos/hypium';
import { SettingsAccess } from '../main/ets/common/SettingsAccess';
import { PlayModeType } from '../main/ets/model/PlayMode';
import { Song } from '../main/ets/model/Song';
import {
  PlaybackPreferencesAudio, PlaybackPreferencesController, PlaybackPreferencesHost
} from '../main/ets/viewmodel/controllers/PlaybackPreferencesController';

class FakePrefsSettings implements SettingsAccess {
  private strings: Map<string, string> = new Map<string, string>();
  private numbers: Map<string, number> = new Map<string, number>();
  private booleans: Map<string, boolean> = new Map<string, boolean>();

  getString(key: string, defValue: string): string {
    const value: string | undefined = this.strings.get(key);
    return value !== undefined ? value : defValue;
  }

  getNumber(key: string, defValue: number): number {
    const value: number | undefined = this.numbers.get(key);
    return value !== undefined ? value : defValue;
  }

  getBoolean(key: string, defValue: boolean): boolean {
    const value: boolean | undefined = this.booleans.get(key);
    return value !== undefined ? value : defValue;
  }

  putString(key: string, value: string): void {
    this.strings.set(key, value);
  }

  putNumber(key: string, value: number): void {
    this.numbers.set(key, value);
  }

  putBoolean(key: string, value: boolean): void {
    this.booleans.set(key, value);
  }
}

class PrefsHostState {
  currentSong: Song | undefined = undefined;
  toasts: string[] = [];
  shuffleRebuilds: number = 0;
  queueShuffleInvalidations: number = 0;
  playMode: PlayModeType = PlayModeType.LIST;
  playbackSpeed: number = 1;
  volumeBalance: boolean = false;
  volumeBalanceTarget: number = -14;
  playWithOtherApps: boolean = false;
  desktopLyricEnabled: boolean = false;
  desktopLyricSupported: boolean = false;
  supportedSetCalls: number = 0;
}

function makePrefsHost(state: PrefsHostState): PlaybackPreferencesHost {
  const host: PlaybackPreferencesHost = {
    currentSong: (): Song | undefined => state.currentSong,
    showToast: (message: string, durationMs?: number): void => {
      state.toasts.push(message);
    },
    rebuildShuffleOrder: (): void => {
      state.shuffleRebuilds++;
    },
    invalidateQueueShuffle: (): void => {
      state.queueShuffleInvalidations++;
    },
    getPlayMode: (): PlayModeType => state.playMode,
    setPlayModeState: (mode: PlayModeType): void => {
      state.playMode = mode;
    },
    getPlaybackSpeed: (): number => state.playbackSpeed,
    setPlaybackSpeedState: (speed: number): void => {
      state.playbackSpeed = speed;
    },
    getVolumeBalance: (): boolean => state.volumeBalance,
    setVolumeBalanceState: (enabled: boolean): void => {
      state.volumeBalance = enabled;
    },
    getVolumeBalanceTarget: (): number => state.volumeBalanceTarget,
    setVolumeBalanceTargetState: (target: number): void => {
      state.volumeBalanceTarget = target;
    },
    getPlayWithOtherApps: (): boolean => state.playWithOtherApps,
    setPlayWithOtherAppsState: (enabled: boolean): void => {
      state.playWithOtherApps = enabled;
    },
    getDesktopLyricEnabled: (): boolean => state.desktopLyricEnabled,
    setDesktopLyricEnabledState: (enabled: boolean): void => {
      state.desktopLyricEnabled = enabled;
    },
    setDesktopLyricSupportedState: (supported: boolean): void => {
      state.desktopLyricSupported = supported;
      state.supportedSetCalls++;
    }
  };
  return host;
}

class PrefsAudioState {
  supportPromise: Promise<boolean | undefined> = Promise.resolve(true);
  loopModes: PlayModeType[] = [];
  speeds: number[] = [];
  volumeBalanceEnabled: boolean[] = [];
  volumeBalanceTargets: number[] = [];
  playWithOtherApps: boolean[] = [];
  desktopEnabled: boolean[] = [];
}

class DeferredSupport {
  promise: Promise<boolean | undefined>;
  private resolveFn: (supported: boolean | undefined) => void =
    (supported: boolean | undefined): void => {
    };

  constructor() {
    this.promise = new Promise<boolean | undefined>(
      (resolve: (value: boolean | undefined) => void): void => {
        this.resolveFn = resolve;
      });
  }

  resolve(supported: boolean | undefined): void {
    this.resolveFn(supported);
  }
}

function makePrefsAudio(state: PrefsAudioState): PlaybackPreferencesAudio {
  const audio: PlaybackPreferencesAudio = {
    setLoopMode: (mode: PlayModeType): void => {
      state.loopModes.push(mode);
    },
    setSpeed: (speed: number): void => {
      state.speeds.push(speed);
    },
    setVolumeBalance: (enabled: boolean, song: Song | undefined, targetLufs: number): void => {
      state.volumeBalanceEnabled.push(enabled);
    },
    setVolumeBalanceTarget: (targetLufs: number, song: Song | undefined): void => {
      state.volumeBalanceTargets.push(targetLufs);
    },
    setPlayWithOtherApps: (enabled: boolean): void => {
      state.playWithOtherApps.push(enabled);
    },
    setDesktopLyricEnabled: (enabled: boolean): void => {
      state.desktopEnabled.push(enabled);
    },
    isDesktopLyricSupported: (): Promise<boolean | undefined> => state.supportPromise
  };
  return audio;
}

export default function playbackPreferencesControllerTest() {
  describe('playback_preferences_controller', () => {
    it('applies_play_mode_and_persists', 0, () => {
      const settings: FakePrefsSettings = new FakePrefsSettings();
      const hostState: PrefsHostState = new PrefsHostState();
      const audioState: PrefsAudioState = new PrefsAudioState();
      const controller: PlaybackPreferencesController =
        new PlaybackPreferencesController(settings, makePrefsAudio(audioState), makePrefsHost(hostState));
      controller.setPlayMode(PlayModeType.SHUFFLE);
      expect(hostState.playMode).assertEqual(PlayModeType.SHUFFLE);
      expect(hostState.shuffleRebuilds).assertEqual(1);
      expect(hostState.queueShuffleInvalidations).assertEqual(1);
      expect(audioState.loopModes.length).assertEqual(1);
      expect(audioState.loopModes[0]).assertEqual(PlayModeType.SHUFFLE);
      expect(settings.getNumber('playMode', 0)).assertEqual(PlayModeType.SHUFFLE);
      expect(hostState.toasts.length).assertEqual(1);
      controller.setPlayMode(PlayModeType.LIST);
      expect(hostState.shuffleRebuilds).assertEqual(1);
      expect(hostState.queueShuffleInvalidations).assertEqual(1);
    });

    it('applies_speed_volume_and_mix_settings', 0, () => {
      const settings: FakePrefsSettings = new FakePrefsSettings();
      const hostState: PrefsHostState = new PrefsHostState();
      const audioState: PrefsAudioState = new PrefsAudioState();
      const controller: PlaybackPreferencesController =
        new PlaybackPreferencesController(settings, makePrefsAudio(audioState), makePrefsHost(hostState));
      controller.setPlaybackSpeed(1.5);
      expect(hostState.playbackSpeed).assertEqual(1.5);
      expect(settings.getNumber('playbackSpeed', 1)).assertEqual(1.5);
      expect(audioState.speeds[0]).assertEqual(1.5);

      controller.setVolumeBalanceMode(2);
      expect(hostState.volumeBalance).assertTrue();
      expect(settings.getBoolean('volumeBalance', false)).assertTrue();
      expect(audioState.volumeBalanceEnabled[0]).assertTrue();

      controller.setPlayWithOtherApps(true);
      expect(hostState.playWithOtherApps).assertTrue();
      expect(settings.getBoolean('playWithOtherApps', false)).assertTrue();
      expect(audioState.playWithOtherApps[0]).assertTrue();
    });

    it('dispose_clears_listener_and_ignores_late_support_result', 0, async () => {
      const settings: FakePrefsSettings = new FakePrefsSettings();
      const hostState: PrefsHostState = new PrefsHostState();
      const audioState: PrefsAudioState = new PrefsAudioState();
      const deferred: DeferredSupport = new DeferredSupport();
      audioState.supportPromise = deferred.promise;
      const controller: PlaybackPreferencesController =
        new PlaybackPreferencesController(settings, makePrefsAudio(audioState), makePrefsHost(hostState));
      let notifications: number = 0;
      controller.setDesktopLyricUiListener((): void => {
        notifications++;
      });
      controller.notifyDesktopLyricUi();
      expect(notifications).assertEqual(1);
      controller.ensureDesktopLyricSupport();
      controller.dispose();
      deferred.resolve(true);
      await Promise.resolve();
      await Promise.resolve();
      expect(hostState.supportedSetCalls).assertEqual(0);
      controller.notifyDesktopLyricUi();
      expect(notifications).assertEqual(1);
    });

    it('applies_support_result_before_dispose', 0, async () => {
      const settings: FakePrefsSettings = new FakePrefsSettings();
      const hostState: PrefsHostState = new PrefsHostState();
      const audioState: PrefsAudioState = new PrefsAudioState();
      const controller: PlaybackPreferencesController =
        new PlaybackPreferencesController(settings, makePrefsAudio(audioState), makePrefsHost(hostState));
      controller.ensureDesktopLyricSupport();
      await Promise.resolve();
      await Promise.resolve();
      expect(hostState.supportedSetCalls).assertEqual(1);
      expect(hostState.desktopLyricSupported).assertTrue();
    });

    it('syncs_desktop_lyric_state_from_system', 0, () => {
      const settings: FakePrefsSettings = new FakePrefsSettings();
      const hostState: PrefsHostState = new PrefsHostState();
      const audioState: PrefsAudioState = new PrefsAudioState();
      const controller: PlaybackPreferencesController =
        new PlaybackPreferencesController(settings, makePrefsAudio(audioState), makePrefsHost(hostState));
      let notifications: number = 0;
      controller.setDesktopLyricUiListener((): void => {
        notifications++;
      });
      controller.syncDesktopLyricEnabledFromSystem(true);
      expect(hostState.desktopLyricEnabled).assertTrue();
      expect(settings.getBoolean('desktopLyricEnabled', false)).assertTrue();
      expect(notifications).assertEqual(1);
    });
  });
}
