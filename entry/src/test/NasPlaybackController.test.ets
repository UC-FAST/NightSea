import { describe, expect, it } from '@ohos/hypium';
import { image } from '@kit.ImageKit';
import { PlayModeType } from '../main/ets/model/PlayMode';
import { I18n } from '../main/ets/common/I18n';
import { Song } from '../main/ets/model/Song';
import { NasStreamSource } from '../main/ets/service/nas/NasStreamSource';
import { NasPlaybackQueue } from '../main/ets/viewmodel/NasPlaybackQueue';
import {
  NasPlaybackAudio, NasPlaybackController, NasPlaybackCoverCache, NasPlaybackHost
} from '../main/ets/viewmodel/controllers/NasPlaybackController';

class OnlineState {
  playMode: PlayModeType = PlayModeType.LIST;
  nasSong: Song | undefined = undefined;
  playing: boolean = false;
  positionMs: number = 0;
  durationMs: number = 0;
  seeking: boolean = false;
  currentIndex: number = 0;
  toasts: string[] = [];
  selfSignedTls: boolean = false;
  nonWifi: boolean = false;
  nonWifiDeferred: DeferredBoolean | undefined = undefined;
  resolveSource: (connectionId: string, remotePath: string) =>
    Promise<NasStreamSource | undefined> =
    (): Promise<NasStreamSource | undefined> => Promise.resolve(undefined);
}

class OnlineAudioState {
  favorites: boolean[] = [];
  loadedSongs: Song[] = [];
  loadedAutoPlay: boolean[] = [];
  loadedStartPositions: number[] = [];
  stopCalls: number = 0;
  invalidateCalls: number = 0;
}

class DeferredSource {
  promise: Promise<NasStreamSource | undefined>;
  private resolveFn: (source: NasStreamSource | undefined) => void =
    (source: NasStreamSource | undefined): void => {
    };

  constructor() {
    this.promise = new Promise<NasStreamSource | undefined>(
      (resolve: (value: NasStreamSource | undefined) => void): void => {
        this.resolveFn = resolve;
      });
  }

  resolve(source: NasStreamSource | undefined): void {
    this.resolveFn(source);
  }
}

class DeferredBoolean {
  promise: Promise<boolean>;
  private resolveFn: (value: boolean) => void = (value: boolean): void => {
  };

  constructor() {
    this.promise = new Promise<boolean>((resolve: (value: boolean) => void): void => {
      this.resolveFn = resolve;
    });
  }

  resolve(value: boolean): void {
    this.resolveFn(value);
  }
}

function makeSong(id: string): Song {
  const song: Song = new Song();
  song.id = id;
  song.title = id;
  song.nasOnly = true;
  song.remoteConnectionId = 'nas-1';
  song.sourcePath = `/${id}.mp3`;
  return song;
}

function makeSource(url: string = 'http://nas/a.mp3', allowSelfSigned: boolean = false): NasStreamSource {
  const source: NasStreamSource = new NasStreamSource();
  source.url = url;
  source.allowSelfSigned = allowSelfSigned;
  return source;
}

function makeHost(state: OnlineState): NasPlaybackHost {
  const host: NasPlaybackHost = {
    showToast: (message: string, durationMs?: number): void => {
      state.toasts.push(message);
    },
    getPlayMode: (): PlayModeType => state.playMode,
    getNasSong: (): Song | undefined => state.nasSong,
    setNasSongState: (song: Song | undefined): void => {
      state.nasSong = song;
    },
    bumpNasQueueVersion: (): void => {
    },
    bumpBackgroundSongVersion: (): void => {
    },
    setCurrentIndex: (index: number): void => {
      state.currentIndex = index;
    },
    setPlaying: (playing: boolean): void => {
      state.playing = playing;
    },
    setPositionMs: (positionMs: number): void => {
      state.positionMs = positionMs;
    },
    setDurationMs: (durationMs: number): void => {
      state.durationMs = durationMs;
    },
    setSeeking: (seeking: boolean): void => {
      state.seeking = seeking;
    },
    bumpPlayRequestGeneration: (): void => {
    },
    setQueueRemovedAt: (index: number): void => {
    },
    resetPlayFailures: (): void => {
    },
    resetLyrics: (): void => {
    },
    loadLyrics: (song: Song, force: boolean): Promise<void> => Promise.resolve(),
    bumpCoverVersionNow: (): void => {
    },
    isNasSelfSignedTls: (connectionId: string): boolean => state.selfSignedTls,
    resolveNasStreamSource: (connectionId: string, remotePath: string):
      Promise<NasStreamSource | undefined> => state.resolveSource(connectionId, remotePath),
    isNonWifiConnected: (): Promise<boolean> => state.nonWifiDeferred !== undefined
      ? state.nonWifiDeferred.promise : Promise.resolve(state.nonWifi)
  };
  return host;
}

function makeAudio(state: OnlineAudioState): NasPlaybackAudio {
  const audio: NasPlaybackAudio = {
    setFavoriteState: (favorite: boolean): void => {
      state.favorites.push(favorite);
    },
    loadNasStream: (song: Song, source: NasStreamSource, autoPlay: boolean,
      startPosition: number): Promise<void> => {
      state.loadedSongs.push(song);
      state.loadedAutoPlay.push(autoPlay);
      state.loadedStartPositions.push(startPosition);
      return Promise.resolve();
    },
    stop: (): Promise<void> => {
      state.stopCalls += 1;
      return Promise.resolve();
    },
    invalidatePlayerCallbacks: (): void => {
      state.invalidateCalls += 1;
    }
  };
  return audio;
}

const emptyCoverCache: NasPlaybackCoverCache = {
  saveNasCover: (id: string, pixelMap: image.PixelMap): Promise<string> => Promise.resolve('')
};

export default function nasPlaybackControllerTest() {
  describe('nas_playback_controller', () => {
    it('discards_stale_stream_resolution_after_leave', 0, async () => {
      const state: OnlineState = new OnlineState();
      const audioState: OnlineAudioState = new OnlineAudioState();
      const deferred: DeferredSource = new DeferredSource();
      state.resolveSource = (): Promise<NasStreamSource | undefined> => deferred.promise;
      const controller: NasPlaybackController = new NasPlaybackController(emptyCoverCache,
        makeAudio(audioState), new NasPlaybackQueue(), makeHost(state));
      const song: Song = makeSong('a');
      state.nasSong = song;
      const task: Promise<void> = controller.startNasTarget(song, 0);
      controller.leaveNasMode();
      deferred.resolve(makeSource());
      await task;
      expect(audioState.favorites.length).assertEqual(0);
      expect(audioState.loadedSongs.length).assertEqual(0);
    });

    it('invalidates_old_player_callbacks_before_source_resolution', 0, () => {
      const state: OnlineState = new OnlineState();
      const audioState: OnlineAudioState = new OnlineAudioState();
      const deferred: DeferredSource = new DeferredSource();
      state.resolveSource = (): Promise<NasStreamSource | undefined> => deferred.promise;
      const queue: NasPlaybackQueue = new NasPlaybackQueue();
      const first: Song = makeSong('a');
      const second: Song = makeSong('b');
      queue.setSongs([first, second], first.id);
      state.nasSong = first;
      state.playing = true;
      state.positionMs = 4500;
      state.durationMs = 18000;
      const controller: NasPlaybackController = new NasPlaybackController(emptyCoverCache,
        makeAudio(audioState), queue, makeHost(state));

      const moved: boolean = controller.nextNasSong();

      expect(moved).assertTrue();
      expect(audioState.invalidateCalls).assertEqual(1);
      expect(audioState.loadedSongs.length).assertEqual(0);
      const current: Song | undefined = state.nasSong;
      expect(current === second).assertTrue();
      expect(state.positionMs).assertEqual(0);
      expect(state.durationMs).assertEqual(0);
      deferred.resolve(makeSource());
    });

    it('loads_online_source_for_current_session', 0, async () => {
      const state: OnlineState = new OnlineState();
      const audioState: OnlineAudioState = new OnlineAudioState();
      state.resolveSource = (): Promise<NasStreamSource | undefined> =>
        Promise.resolve(makeSource());
      const controller: NasPlaybackController = new NasPlaybackController(emptyCoverCache,
        makeAudio(audioState), new NasPlaybackQueue(), makeHost(state));
      const song: Song = makeSong('a');
      state.nasSong = song;
      await controller.startNasTarget(song, 320);
      expect(audioState.favorites.length).assertEqual(1);
      expect(audioState.favorites[0]).assertFalse();
      expect(audioState.loadedSongs.length).assertEqual(1);
      expect(audioState.loadedSongs[0].id).assertEqual('a');
      expect(audioState.loadedAutoPlay[0]).assertTrue();
      expect(audioState.loadedStartPositions[0]).assertEqual(320);
    });

    it('rejects_self_signed_https_stream', 0, async () => {
      const state: OnlineState = new OnlineState();
      const audioState: OnlineAudioState = new OnlineAudioState();
      state.resolveSource = (): Promise<NasStreamSource | undefined> =>
        Promise.resolve(makeSource('https://nas/a.mp3', true));
      const controller: NasPlaybackController = new NasPlaybackController(emptyCoverCache,
        makeAudio(audioState), new NasPlaybackQueue(), makeHost(state));
      const song: Song = makeSong('a');
      state.nasSong = song;
      await controller.startNasTarget(song, 0);
      expect(state.playing).assertFalse();
      expect(state.toasts.length).assertEqual(1);
      expect(audioState.loadedSongs.length).assertEqual(0);
    });

    it('rejects_self_signed_connection_in_play_nas_online', 0, () => {
      const state: OnlineState = new OnlineState();
      const audioState: OnlineAudioState = new OnlineAudioState();
      state.selfSignedTls = true;
      const controller: NasPlaybackController = new NasPlaybackController(emptyCoverCache,
        makeAudio(audioState), new NasPlaybackQueue(), makeHost(state));
      const song: Song = makeSong('a');
      const started: boolean = controller.playNasOnline([song], song.id);
      expect(started).assertFalse();
      expect(state.toasts.length).assertEqual(1);
      expect(audioState.loadedSongs.length).assertEqual(0);
    });

    it('accepts_smb_connection_in_play_nas_online', 0, async () => {
      const state: OnlineState = new OnlineState();
      const audioState: OnlineAudioState = new OnlineAudioState();
      state.resolveSource = (): Promise<NasStreamSource | undefined> =>
        Promise.resolve(makeSource());
      const controller: NasPlaybackController = new NasPlaybackController(emptyCoverCache,
        makeAudio(audioState), new NasPlaybackQueue(), makeHost(state));
      const song: Song = makeSong('a');
      const started: boolean = controller.playNasOnline([song], song.id);
      expect(started).assertTrue();
      expect(state.nasSong === song).assertTrue();
      expect(state.toasts.length).assertEqual(0);
      await Promise.resolve();
      await Promise.resolve();
      await Promise.resolve();
    });

    it('stops_online_playback_when_owning_connection_removed', 0, async () => {
      const state: OnlineState = new OnlineState();
      const audioState: OnlineAudioState = new OnlineAudioState();
      const queue: NasPlaybackQueue = new NasPlaybackQueue();
      const song: Song = makeSong('a');
      queue.setSongs([song], song.id);
      state.nasSong = song;
      state.playing = true;
      state.positionMs = 1200;
      state.durationMs = 5000;
      state.seeking = true;
      state.currentIndex = 3;
      const controller: NasPlaybackController = new NasPlaybackController(emptyCoverCache,
        makeAudio(audioState), queue, makeHost(state));

      const stopped: boolean = await controller.stopForRemovedConnection('nas-1');

      expect(stopped).assertTrue();
      expect(state.nasSong === undefined).assertTrue();
      expect(queue.count()).assertEqual(0);
      expect(state.playing).assertFalse();
      expect(state.positionMs).assertEqual(0);
      expect(state.durationMs).assertEqual(0);
      expect(state.seeking).assertFalse();
      expect(state.currentIndex).assertEqual(-1);
      expect(audioState.stopCalls).assertEqual(1);
      expect(state.toasts.length).assertEqual(0);
    });

    it('toasts_mobile_data_warning_on_non_wifi_online_playback', 0, async () => {
      const state: OnlineState = new OnlineState();
      const audioState: OnlineAudioState = new OnlineAudioState();
      state.nonWifi = true;
      state.resolveSource = (): Promise<NasStreamSource | undefined> =>
        Promise.resolve(makeSource());
      const controller: NasPlaybackController = new NasPlaybackController(emptyCoverCache,
        makeAudio(audioState), new NasPlaybackQueue(), makeHost(state));
      const song: Song = makeSong('a');
      state.nasSong = song;
      await controller.startNasTarget(song, 0);
      await Promise.resolve();
      expect(state.toasts.length).assertEqual(1);
      expect(state.toasts[0]).assertEqual(I18n.t('online_playback_mobile_data_warning'));
    });

    it('skips_mobile_data_warning_on_wifi', 0, async () => {
      const state: OnlineState = new OnlineState();
      const audioState: OnlineAudioState = new OnlineAudioState();
      state.nonWifi = false;
      state.resolveSource = (): Promise<NasStreamSource | undefined> =>
        Promise.resolve(makeSource());
      const controller: NasPlaybackController = new NasPlaybackController(emptyCoverCache,
        makeAudio(audioState), new NasPlaybackQueue(), makeHost(state));
      const song: Song = makeSong('a');
      state.nasSong = song;
      await controller.startNasTarget(song, 0);
      await Promise.resolve();
      expect(state.toasts.length).assertEqual(0);
    });

    it('restore_online_playback_warns_on_non_wifi', 0, async () => {
      const state: OnlineState = new OnlineState();
      const audioState: OnlineAudioState = new OnlineAudioState();
      state.nonWifi = true;
      state.resolveSource = (): Promise<NasStreamSource | undefined> =>
        Promise.resolve(makeSource());
      const controller: NasPlaybackController = new NasPlaybackController(emptyCoverCache,
        makeAudio(audioState), new NasPlaybackQueue(), makeHost(state));
      const song: Song = makeSong('a');

      controller.restoreNasPlayback(song, 0, true);
      await Promise.resolve();
      await Promise.resolve();
      await Promise.resolve();
      await Promise.resolve();

      expect(state.toasts.length).assertEqual(1);
      expect(state.toasts[0]).assertEqual(I18n.t('online_playback_mobile_data_warning'));
    });

    it('restore_paused_online_playback_warns_on_non_wifi', 0, async () => {
      const state: OnlineState = new OnlineState();
      const audioState: OnlineAudioState = new OnlineAudioState();
      state.nonWifi = true;
      state.resolveSource = (): Promise<NasStreamSource | undefined> =>
        Promise.resolve(makeSource());
      const controller: NasPlaybackController = new NasPlaybackController(emptyCoverCache,
        makeAudio(audioState), new NasPlaybackQueue(), makeHost(state));
      const song: Song = makeSong('a');

      controller.restoreNasPlayback(song, 30000, false);
      await Promise.resolve();
      await Promise.resolve();
      await Promise.resolve();
      await Promise.resolve();

      expect(state.toasts.length).assertEqual(1);
      expect(state.toasts[0]).assertEqual(I18n.t('online_playback_mobile_data_warning'));
      expect(audioState.loadedAutoPlay[0]).assertFalse();
    });

    it('restore_online_playback_skips_mobile_data_warning_on_wifi', 0, async () => {
      const state: OnlineState = new OnlineState();
      const audioState: OnlineAudioState = new OnlineAudioState();
      state.nonWifi = false;
      state.resolveSource = (): Promise<NasStreamSource | undefined> =>
        Promise.resolve(makeSource());
      const controller: NasPlaybackController = new NasPlaybackController(emptyCoverCache,
        makeAudio(audioState), new NasPlaybackQueue(), makeHost(state));
      const song: Song = makeSong('a');

      controller.restoreNasPlayback(song, 0, true);
      await Promise.resolve();
      await Promise.resolve();
      await Promise.resolve();
      await Promise.resolve();

      expect(state.toasts.length).assertEqual(0);
    });

    it('ignores_stale_mobile_data_warning_after_session_change', 0, async () => {
      const state: OnlineState = new OnlineState();
      const audioState: OnlineAudioState = new OnlineAudioState();
      const deferredNetwork: DeferredBoolean = new DeferredBoolean();
      state.nonWifiDeferred = deferredNetwork;
      state.resolveSource = (): Promise<NasStreamSource | undefined> =>
        Promise.resolve(makeSource());
      const controller: NasPlaybackController = new NasPlaybackController(emptyCoverCache,
        makeAudio(audioState), new NasPlaybackQueue(), makeHost(state));
      const song: Song = makeSong('a');
      state.nasSong = song;
      await controller.startNasTarget(song, 0);
      controller.leaveNasMode();
      deferredNetwork.resolve(true);
      await Promise.resolve();
      await Promise.resolve();
      expect(state.toasts.length).assertEqual(0);
    });

    it('ignores_connection_removed_for_unrelated_connection', 0, async () => {
      const state: OnlineState = new OnlineState();
      const audioState: OnlineAudioState = new OnlineAudioState();
      const queue: NasPlaybackQueue = new NasPlaybackQueue();
      const song: Song = makeSong('a');
      queue.setSongs([song], song.id);
      state.nasSong = song;
      state.playing = true;
      const controller: NasPlaybackController = new NasPlaybackController(emptyCoverCache,
        makeAudio(audioState), queue, makeHost(state));

      const stopped: boolean = await controller.stopForRemovedConnection('nas-2');

      expect(stopped).assertFalse();
      expect(state.nasSong === song).assertTrue();
      expect(queue.count()).assertEqual(1);
      expect(state.playing).assertTrue();
      expect(audioState.stopCalls).assertEqual(0);
    });

    it('restores_online_playback_from_position', 0, async () => {
      const state: OnlineState = new OnlineState();
      const audioState: OnlineAudioState = new OnlineAudioState();
      const queue: NasPlaybackQueue = new NasPlaybackQueue();
      const old: Song = makeSong('old');
      queue.setSongs([old], old.id);
      state.nasSong = old;
      state.resolveSource = (): Promise<NasStreamSource | undefined> =>
        Promise.resolve(makeSource());
      const controller: NasPlaybackController = new NasPlaybackController(emptyCoverCache,
        makeAudio(audioState), queue, makeHost(state));
      const song: Song = makeSong('a');
      song.durationMs = 180000;

      controller.restoreNasPlayback(song, 42000, true);
      await Promise.resolve();
      await Promise.resolve();
      await Promise.resolve();

      expect(state.nasSong === song).assertTrue();
      expect(state.playing).assertTrue();
      expect(state.positionMs).assertEqual(42000);
      expect(state.durationMs).assertEqual(180000);
      expect(state.seeking).assertFalse();
      expect(state.currentIndex).assertEqual(-1);
      expect(queue.count()).assertEqual(1);
      expect(queue.current() === song).assertTrue();
      expect(audioState.loadedSongs.length).assertEqual(1);
      expect(audioState.loadedAutoPlay[0]).assertTrue();
      expect(audioState.loadedStartPositions[0]).assertEqual(42000);
      expect(state.toasts.length).assertEqual(0);
    });

    it('restores_paused_online_playback_without_autoplay', 0, async () => {
      const state: OnlineState = new OnlineState();
      const audioState: OnlineAudioState = new OnlineAudioState();
      state.resolveSource = (): Promise<NasStreamSource | undefined> =>
        Promise.resolve(makeSource());
      const controller: NasPlaybackController = new NasPlaybackController(emptyCoverCache,
        makeAudio(audioState), new NasPlaybackQueue(), makeHost(state));
      const song: Song = makeSong('a');
      song.durationMs = 90000;

      controller.restoreNasPlayback(song, 30000, false);
      await Promise.resolve();
      await Promise.resolve();
      await Promise.resolve();

      expect(state.nasSong === song).assertTrue();
      expect(state.playing).assertFalse();
      expect(state.positionMs).assertEqual(30000);
      expect(state.durationMs).assertEqual(90000);
      expect(audioState.loadedSongs.length).assertEqual(1);
      expect(audioState.loadedAutoPlay[0]).assertFalse();
      expect(audioState.loadedStartPositions[0]).assertEqual(30000);
    });

    it('restores_online_playback_toasts_when_source_unavailable', 0, async () => {
      const state: OnlineState = new OnlineState();
      const audioState: OnlineAudioState = new OnlineAudioState();
      const queue: NasPlaybackQueue = new NasPlaybackQueue();
      state.resolveSource = (): Promise<NasStreamSource | undefined> =>
        Promise.resolve(undefined);
      const controller: NasPlaybackController = new NasPlaybackController(emptyCoverCache,
        makeAudio(audioState), queue, makeHost(state));
      const song: Song = makeSong('a');

      controller.restoreNasPlayback(song, 1000, true);
      await Promise.resolve();
      await Promise.resolve();
      await Promise.resolve();

      expect(state.nasSong === song).assertTrue();
      expect(state.playing).assertFalse();
      expect(state.toasts.length).assertEqual(1);
      expect(state.toasts[0]).assertEqual(I18n.t('online_playback_unavailable'));
      expect(audioState.loadedSongs.length).assertEqual(0);
      expect(queue.count()).assertEqual(1);
      expect(queue.current() === song).assertTrue();
    });
  });
}
