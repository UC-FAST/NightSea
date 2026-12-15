import { describe, expect, it } from '@ohos/hypium';
import { common } from '@kit.AbilityKit';
import { LyricsLine } from '../main/ets/model/Lyrics';
import { Song } from '../main/ets/model/Song';
import {
  LyricsCloudBridgeHost, LyricsHost, LyricsRequestSession
} from '../main/ets/viewmodel/controllers/LyricsHost';
import { LyricsCacheAccess } from '../main/ets/service/cache/LyricsCacheAccess';
import { LyricsSource } from '../main/ets/service/cache/LyricsSource';
import { LyricsCloudGateway } from '../main/ets/viewmodel/controllers/LyricsCloudGateway';
import { LyricsCloudSyncBridge } from '../main/ets/viewmodel/controllers/LyricsCloudSyncBridge';
import {
  LyricsPlaybackOutput, LyricsTimelinePresenter
} from '../main/ets/viewmodel/controllers/LyricsTimelinePresenter';

class TestBridgeContext {
  name: string = 'bridge-context';
}

class DeferredPull {
  promise: Promise<boolean>;
  private resolveFn: (handled: boolean) => void = (handled: boolean): void => {
  };

  constructor() {
    this.promise = new Promise<boolean>((resolve: (value: boolean) => void): void => {
      this.resolveFn = resolve;
    });
  }

  resolve(handled: boolean): void {
    this.resolveFn(handled);
  }
}

class FakeLyricsCache implements LyricsCacheAccess {
  private content: Map<string, string> = new Map<string, string>();
  private sources: Map<string, LyricsSource> = new Map<string, LyricsSource>();
  private missed: Set<string> = new Set<string>();
  private cleared: Set<string> = new Set<string>();

  loadLyrics(id: string): string {
    return this.content.get(id) ?? '';
  }

  saveLyrics(id: string, content: string, sourceType: string = '', sourceDetail: string = ''): boolean {
    this.content.set(id, content);
    this.sources.set(id, new LyricsSource(sourceType, sourceDetail));
    return true;
  }

  saveLyricsFromCloud(id: string, content: string, sourceType: string = '',
    sourceDetail: string = '', updatedAt: number = 0): boolean {
    return this.saveLyrics(id, content, sourceType, sourceDetail);
  }

  getLyricsUpdatedAt(id: string): number {
    return 0;
  }

  touchLyricsUpdatedAt(id: string, updatedAt: number): void {
  }

  getLyricsClearedAt(id: string): number {
    return 0;
  }

  hasCachedLyrics(id: string): boolean {
    return this.content.has(id);
  }

  deleteLyrics(id: string): void {
    this.content.delete(id);
  }

  hasLyrics(id: string): boolean {
    return this.content.has(id);
  }

  markLyricsMissed(id: string): void {
    this.missed.add(id);
  }

  isLyricsMissed(id: string): boolean {
    return this.missed.has(id);
  }

  markLyricsUserCleared(id: string): void {
    this.cleared.add(id);
  }

  markLyricsUserClearedAt(id: string, at: number): void {
    this.cleared.add(id);
  }

  clearLyricsUserCleared(id: string): void {
    this.cleared.delete(id);
  }

  isLyricsUserCleared(id: string): boolean {
    return this.cleared.has(id);
  }

  getLyricsSource(id: string): LyricsSource {
    const source: LyricsSource | undefined = this.sources.get(id);
    return source !== undefined ? source : new LyricsSource();
  }

  getLyricsSourcePreference(songKey: string): string {
    return '';
  }

  setLyricsSourcePreference(songKey: string, source: string): boolean {
    return false;
  }

  getLyricsCacheSize(): number {
    return 0;
  }

  clearLyrics(): number {
    return 0;
  }
}

class LyricsBridgeHostState {
  songs: Song[] = [];
  currentIndex: number = 0;
  currentSong: Song | undefined = undefined;
  positionMs: number = 0;
  durationMs: number = 0;
  bridgeContext: TestBridgeContext | undefined = new TestBridgeContext();
  lyricsLines: LyricsLine[] = [];
  currentLyricIndex: number = -1;
  loading: boolean = false;
  failed: boolean = false;
  noTimeline: boolean = false;
  cleared: boolean = false;
  sourceVersionBumps: number = 0;
  cloudApplied: Set<string> = new Set<string>();
  toasts: string[] = [];
  setLyricsLinesCalls: number = 0;
}

function makeLyricsHost(state: LyricsBridgeHostState): LyricsHost {
  const host: LyricsHost = {
    getSongs: (): Song[] => state.songs,
    getCurrentIndex: (): number => state.currentIndex,
    getCurrentSong: (): Song | undefined => state.currentSong,
    getPositionMs: (): number => state.positionMs,
    getDurationMs: (): number => state.durationMs,
    getContext: (): common.UIAbilityContext | undefined => undefined,
    getLyricsLines: (): LyricsLine[] => state.lyricsLines,
    getCurrentLyricIndex: (): number => state.currentLyricIndex,
    indexOfId: (songId: string): number => {
      for (let i = 0; i < state.songs.length; i++) {
        if (state.songs[i].id === songId) {
          return i;
        }
      }
      return -1;
    },
    setLyricsLines: (lines: LyricsLine[]): void => {
      state.lyricsLines = lines;
      state.setLyricsLinesCalls++;
    },
    setCurrentLyricIndex: (index: number): void => {
      state.currentLyricIndex = index;
    },
    setLyricsLoading: (loading: boolean): void => {
      state.loading = loading;
    },
    setLyricsFailed: (failed: boolean): void => {
      state.failed = failed;
    },
    setLyricsNoTimeline: (noTimeline: boolean): void => {
      state.noTimeline = noTimeline;
    },
    setLyricsCleared: (cleared: boolean): void => {
      state.cleared = cleared;
    },
    setSaveAsPreparingLyrics: (value: boolean): void => {
    },
    bumpLyricsSourceVersion: (): void => {
      state.sourceVersionBumps++;
    },
    markCloudLyricsApplied: (songId: string): void => {
      state.cloudApplied.add(songId);
    },
    clearCloudLyricsApplied: (songId: string): void => {
      state.cloudApplied.delete(songId);
    },
    isCloudLyricsApplied: (songId: string): boolean => state.cloudApplied.has(songId),
    showToast: (message: string, durationMs?: number): void => {
      state.toasts.push(message);
    }
  };
  return host;
}

function makeBridgeHost(state: LyricsBridgeHostState): LyricsCloudBridgeHost<TestBridgeContext> {
  const host: LyricsCloudBridgeHost<TestBridgeContext> = {
    getSongs: (): Song[] => state.songs,
    getCurrentIndex: (): number => state.currentIndex,
    getContext: (): TestBridgeContext | undefined => state.bridgeContext,
    indexOfId: (songId: string): number => {
      for (let i = 0; i < state.songs.length; i++) {
        if (state.songs[i].id === songId) {
          return i;
        }
      }
      return -1;
    },
    setLyricsLoading: (loading: boolean): void => {
      state.loading = loading;
    },
    setLyricsFailed: (failed: boolean): void => {
      state.failed = failed;
    },
    setLyricsCleared: (cleared: boolean): void => {
      state.cleared = cleared;
    },
    bumpLyricsSourceVersion: (): void => {
      state.sourceVersionBumps++;
    },
    markCloudLyricsApplied: (songId: string): void => {
      state.cloudApplied.add(songId);
    },
    clearCloudLyricsApplied: (songId: string): void => {
      state.cloudApplied.delete(songId);
    },
    isCloudLyricsApplied: (songId: string): boolean => state.cloudApplied.has(songId),
    showToast: (message: string, durationMs?: number): void => {
      state.toasts.push(message);
    }
  };
  return host;
}

class FakeLyricsGateway implements LyricsCloudGateway<TestBridgeContext> {
  syncIncludesTable: boolean = true;
  available: boolean = true;
  refreshResult: boolean = false;
  refreshCalls: number = 0;
  reconcileCalls: number = 0;
  materializeCalls: number = 0;
  changedIds: string[] = [];
  pullCalls: number = 0;
  queueSaveCalls: number = 0;
  pullImpl: (context: TestBridgeContext, song: Song, cache: LyricsCacheAccess,
    force: boolean) => Promise<boolean> =
    (): Promise<boolean> => Promise.resolve(false);

  didLastSyncInclude(table: string): boolean {
    return this.syncIncludesTable;
  }

  refreshIfCloudDiffers(context: TestBridgeContext, song: Song, cache: LyricsCacheAccess,
    isStillCloudApplied: () => boolean): Promise<boolean> {
    this.refreshCalls++;
    return Promise.resolve(this.refreshResult);
  }

  reconcileLocal(context: TestBridgeContext, songs: Song[], cache: LyricsCacheAccess): Promise<number> {
    this.reconcileCalls++;
    return Promise.resolve(1);
  }

  materialize(songs: Song[], cache: LyricsCacheAccess): Promise<string[]> {
    this.materializeCalls++;
    return Promise.resolve(this.changedIds);
  }

  pull(context: TestBridgeContext, song: Song, cache: LyricsCacheAccess,
    force: boolean = false): Promise<boolean> {
    this.pullCalls++;
    return this.pullImpl(context, song, cache, force);
  }

  isAvailable(): boolean {
    return this.available;
  }

  queueSave(context: TestBridgeContext | undefined, song: Song, content: string,
    sourceType: string, sourceDetail: string): void {
    this.queueSaveCalls++;
  }
}

class FakePlaybackOutput implements LyricsPlaybackOutput {
  setLyricsCalls: number = 0;
  updateCalls: number = 0;
  setLyrics: (lyric: string, singleLine: string, nextLine?: string) => void =
    (lyric: string, singleLine: string, nextLine?: string): void => {
      this.setLyricsCalls++;
    };
  updateLyricLine: (singleLine: string, nextLine?: string) => void =
    (singleLine: string, nextLine?: string): void => {
      this.updateCalls++;
    };
}

function makeSong(id: string): Song {
  const song: Song = new Song();
  song.id = id;
  song.title = id;
  return song;
}

export default function lyricsCloudSyncBridgeTest() {
  describe('lyrics_cloud_sync_bridge', () => {
    it('coalesces_concurrent_cloud_merge_and_reconciles_once', 0, async () => {
      const cache: FakeLyricsCache = new FakeLyricsCache();
      const hostState: LyricsBridgeHostState = new LyricsBridgeHostState();
      hostState.songs = [makeSong('a')];
      hostState.currentIndex = 0;
      const host: LyricsHost = makeLyricsHost(hostState);
      const output: FakePlaybackOutput = new FakePlaybackOutput();
      const presenter: LyricsTimelinePresenter = new LyricsTimelinePresenter(output, host);
      const gateway: FakeLyricsGateway = new FakeLyricsGateway();
      const bridge: LyricsCloudSyncBridge<TestBridgeContext> = new LyricsCloudSyncBridge<TestBridgeContext>(cache, makeBridgeHost(hostState),
        new LyricsRequestSession(), presenter, (song: Song): void => {
        }, gateway);
      const first: Promise<void> = bridge.pullCloudLyricsFromCloud(true);
      const second: Promise<void> = bridge.pullCloudLyricsFromCloud(true);
      await first;
      await second;
      expect(gateway.reconcileCalls).assertEqual(1);
      expect(gateway.materializeCalls).assertEqual(1);
    });

    it('skips_merge_without_lyrics_table_marker', 0, async () => {
      const cache: FakeLyricsCache = new FakeLyricsCache();
      const hostState: LyricsBridgeHostState = new LyricsBridgeHostState();
      const host: LyricsHost = makeLyricsHost(hostState);
      const presenter: LyricsTimelinePresenter =
        new LyricsTimelinePresenter(new FakePlaybackOutput(), host);
      const gateway: FakeLyricsGateway = new FakeLyricsGateway();
      gateway.syncIncludesTable = false;
      const bridge: LyricsCloudSyncBridge<TestBridgeContext> = new LyricsCloudSyncBridge<TestBridgeContext>(cache, makeBridgeHost(hostState),
        new LyricsRequestSession(), presenter, (song: Song): void => {
        }, gateway);
      await bridge.pullCloudLyricsFromCloud(false);
      expect(gateway.refreshCalls).assertEqual(0);
      expect(gateway.reconcileCalls).assertEqual(0);
      expect(gateway.materializeCalls).assertEqual(0);
    });

    it('load_from_cloud_ignores_stale_token', 0, async () => {
      const cache: FakeLyricsCache = new FakeLyricsCache();
      cache.saveLyrics('a', '[00:01.00]hello', 'api', 'qq');
      const hostState: LyricsBridgeHostState = new LyricsBridgeHostState();
      hostState.songs = [makeSong('a')];
      const host: LyricsHost = makeLyricsHost(hostState);
      const presenter: LyricsTimelinePresenter =
        new LyricsTimelinePresenter(new FakePlaybackOutput(), host);
      const session: LyricsRequestSession = new LyricsRequestSession();
      session.token = 5;
      const gateway: FakeLyricsGateway = new FakeLyricsGateway();
      const deferred: DeferredPull = new DeferredPull();
      gateway.pullImpl = (): Promise<boolean> => deferred.promise;
      const bridge: LyricsCloudSyncBridge<TestBridgeContext> = new LyricsCloudSyncBridge<TestBridgeContext>(cache, makeBridgeHost(hostState),
        session, presenter, (song: Song): void => {
        }, gateway);
      const task: Promise<boolean> = bridge.loadLyricsFromCloud(makeSong('a'), 5);
      session.token = 6;
      deferred.resolve(true);
      const handled: boolean = await task;
      expect(handled).assertTrue();
      expect(hostState.setLyricsLinesCalls).assertEqual(0);
      expect(hostState.cloudApplied.has('a')).assertFalse();
      expect(hostState.sourceVersionBumps).assertEqual(0);
    });

    it('load_from_cloud_applies_when_token_matches', 0, async () => {
      const cache: FakeLyricsCache = new FakeLyricsCache();
      cache.saveLyrics('a', '[00:01.00]hello', 'api', 'qq');
      const hostState: LyricsBridgeHostState = new LyricsBridgeHostState();
      const host: LyricsHost = makeLyricsHost(hostState);
      const presenter: LyricsTimelinePresenter =
        new LyricsTimelinePresenter(new FakePlaybackOutput(), host);
      const session: LyricsRequestSession = new LyricsRequestSession();
      session.token = 1;
      const gateway: FakeLyricsGateway = new FakeLyricsGateway();
      gateway.pullImpl = (): Promise<boolean> => Promise.resolve(true);
      const bridge: LyricsCloudSyncBridge<TestBridgeContext> = new LyricsCloudSyncBridge<TestBridgeContext>(cache, makeBridgeHost(hostState),
        session, presenter, (song: Song): void => {
        }, gateway);
      const handled: boolean = await bridge.loadLyricsFromCloud(makeSong('a'), 1);
      expect(handled).assertTrue();
      expect(hostState.setLyricsLinesCalls).assertEqual(1);
      expect(hostState.cloudApplied.has('a')).assertTrue();
      expect(hostState.sourceVersionBumps).assertEqual(1);
    });

    it('manual_pull_aborts_when_token_changes', 0, async () => {
      const cache: FakeLyricsCache = new FakeLyricsCache();
      const hostState: LyricsBridgeHostState = new LyricsBridgeHostState();
      hostState.songs = [makeSong('a')];
      hostState.currentIndex = 0;
      const host: LyricsHost = makeLyricsHost(hostState);
      const presenter: LyricsTimelinePresenter =
        new LyricsTimelinePresenter(new FakePlaybackOutput(), host);
      const session: LyricsRequestSession = new LyricsRequestSession();
      const gateway: FakeLyricsGateway = new FakeLyricsGateway();
      const deferred: DeferredPull = new DeferredPull();
      gateway.pullImpl = (): Promise<boolean> => deferred.promise;
      const bridge: LyricsCloudSyncBridge<TestBridgeContext> = new LyricsCloudSyncBridge<TestBridgeContext>(cache, makeBridgeHost(hostState),
        session, presenter, (song: Song): void => {
        }, gateway);
      const task: Promise<boolean> = bridge.pullCloudLyrics('a');
      expect(hostState.loading).assertTrue();
      session.token = session.token + 1;
      deferred.resolve(true);
      const handled: boolean = await task;
      expect(handled).assertFalse();
      expect(hostState.toasts.length).assertEqual(0);
      expect(hostState.setLyricsLinesCalls).assertEqual(0);
    });

    it('delegates_availability_to_gateway', 0, () => {
      const cache: FakeLyricsCache = new FakeLyricsCache();
      const hostState: LyricsBridgeHostState = new LyricsBridgeHostState();
      const host: LyricsHost = makeLyricsHost(hostState);
      const presenter: LyricsTimelinePresenter =
        new LyricsTimelinePresenter(new FakePlaybackOutput(), host);
      const gateway: FakeLyricsGateway = new FakeLyricsGateway();
      const bridge: LyricsCloudSyncBridge<TestBridgeContext> = new LyricsCloudSyncBridge<TestBridgeContext>(cache, makeBridgeHost(hostState),
        new LyricsRequestSession(), presenter, (song: Song): void => {
        }, gateway);
      expect(bridge.isCloudLyricsAvailable()).assertTrue();
      gateway.available = false;
      expect(bridge.isCloudLyricsAvailable()).assertFalse();
    });
  });
}
