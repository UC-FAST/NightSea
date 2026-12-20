import { describe, expect, it } from '@ohos/hypium';
import { SettingsAccess } from '../main/ets/common/SettingsAccess';
import { AUTO_FOLDER_SYNC_MIN_INTERVAL_MS } from '../main/ets/common/FolderSyncTiming';
import { TimerScheduler } from '../main/ets/common/TimerScheduler';
import { SongSortMode } from '../main/ets/model/Song';
import { MusicFolderService } from '../main/ets/service/MusicFolderService';
import { MusicFolderAutoSyncHost, MusicFolderAutoSyncScheduler } from '../main/ets/viewmodel/controllers/MusicFolderAutoSyncScheduler';
import {
  LEGACY_AUTO_SYNC_FOLDER_KEYS_KEY,
  MUSIC_FOLDER_AUTO_SYNC_KEYS_KEY
} from '../main/ets/common/LocalStorageNamingRules';
import { LyricsUiSignalController, LyricsUiSignalHost } from '../main/ets/viewmodel/controllers/LyricsUiSignalController';
import { StatsSortHost, StatsSortScheduler } from '../main/ets/viewmodel/controllers/StatsSortScheduler';

class FakeTimerScheduler implements TimerScheduler {
  private nextId: number = 1;
  pending: Map<number, () => void> = new Map<number, () => void>();
  clearedIds: number[] = [];
  lastId: number = -1;

  setTimeout(handler: () => void, delayMs: number): number {
    const id: number = this.nextId++;
    this.pending.set(id, handler);
    this.lastId = id;
    return id;
  }

  clearTimeout(id: number): void {
    this.pending.delete(id);
    this.clearedIds.push(id);
  }

  run(id: number): void {
    const handler: (() => void) | undefined = this.pending.get(id);
    if (handler === undefined) {
      return;
    }
    this.pending.delete(id);
    handler();
  }

  runLast(): void {
    this.run(this.lastId);
  }

  runAll(): void {
    const handlers: Array<() => void> = [];
    this.pending.forEach((handler: () => void) => {
      handlers.push(handler);
    });
    this.pending.clear();
    for (let i = 0; i < handlers.length; i++) {
      handlers[i]();
    }
  }
}

class FakeSettings implements SettingsAccess {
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

class StatsHostState {
  sortMode: SongSortMode = SongSortMode.RECENT;
  applyCalls: number = 0;
  bumpCalls: number = 0;
  persisted: boolean[] = [];
}

function makeStatsHost(state: StatsHostState): StatsSortHost {
  const host: StatsSortHost = {
    getSortMode: (): SongSortMode => state.sortMode,
    applySort: (persist: boolean): void => {
      state.applyCalls++;
      state.persisted.push(persist);
    },
    bumpLibraryVersion: (): void => {
      state.bumpCalls++;
    }
  };
  return host;
}

class LyricsSignalState {
  recenterSeq: number = 0;
  rebuildSeq: number = 0;
  externalUri: string = '';
  externalName: string = '';
  externalSeq: number = 0;
}

function makeLyricsSignalHost(state: LyricsSignalState): LyricsUiSignalHost {
  const host: LyricsUiSignalHost = {
    setExternalLyricsUri: (uri: string): void => {
      state.externalUri = uri;
    },
    setExternalLyricsFileName: (fileName: string): void => {
      state.externalName = fileName;
    },
    bumpExternalLyricsSeq: (): void => {
      state.externalSeq++;
    },
    bumpLyricsRecenterSeq: (): void => {
      state.recenterSeq++;
    },
    bumpLyricsRebuildSeq: (): void => {
      state.rebuildSeq++;
    }
  };
  return host;
}

class MusicFolderAutoState {
  initialized: boolean = true;
  musicFolderSyncing: boolean = false;
  importing: boolean = false;
  musicFolderUris: string[] = ['uri://folder'];
  autoKeys: string[] = [];
  autoSyncingFlags: boolean[] = [];
  syncCalls: string[][] = [];
}

function makeFolderHost(state: MusicFolderAutoState): MusicFolderAutoSyncHost {
  const host: MusicFolderAutoSyncHost = {
    isInitialized: (): boolean => state.initialized,
    isMusicFolderSyncing: (): boolean => state.musicFolderSyncing,
    isImporting: (): boolean => state.importing,
    getMusicFolderUris: (): string[] => state.musicFolderUris,
    getMusicFolderAutoSyncKeys: (): string[] => state.autoKeys,
    setMusicFolderAutoSyncKeys: (keys: string[]): void => {
      state.autoKeys = keys;
    },
    setFolderAutoSyncing: (syncing: boolean): void => {
      state.autoSyncingFlags.push(syncing);
    },
    syncMusicFoldersAuto: (uris: string[]): Promise<void> => {
      state.syncCalls.push(uris);
      return Promise.resolve();
    }
  };
  return host;
}

export default function schedulerTimersTest() {
  describe('scheduler_timers', () => {
    it('stats_sort_coalesces_and_flushes_debounced', 0, () => {
      const timers: FakeTimerScheduler = new FakeTimerScheduler();
      const state: StatsHostState = new StatsHostState();
      const scheduler: StatsSortScheduler = new StatsSortScheduler(makeStatsHost(state), timers);
      scheduler.onStatsChanged(true);
      scheduler.onStatsChanged(true);
      expect(timers.pending.size).assertEqual(1);
      timers.runLast();
      expect(state.applyCalls).assertEqual(1);
      expect(state.bumpCalls).assertEqual(1);
      expect(state.persisted[0]).assertFalse();
    });

    it('stats_sort_defers_when_hidden_and_reset_cancels', 0, () => {
      const timers: FakeTimerScheduler = new FakeTimerScheduler();
      const state: StatsHostState = new StatsHostState();
      const scheduler: StatsSortScheduler = new StatsSortScheduler(makeStatsHost(state), timers);
      scheduler.setLibraryListVisible(false);
      scheduler.onStatsChanged(true);
      expect(timers.pending.size).assertEqual(0);
      scheduler.setLibraryListVisible(true);
      expect(state.applyCalls).assertEqual(1);

      scheduler.onStatsChanged(true);
      const pendingId: number = timers.lastId;
      scheduler.reset();
      expect(timers.pending.size).assertEqual(0);
      expect(timers.clearedIds.length).assertEqual(1);
      expect(timers.clearedIds[0]).assertEqual(pendingId);
      timers.run(pendingId);
      expect(state.applyCalls).assertEqual(1);
    });

    it('stats_sort_ignores_sort_modes_without_relevance', 0, () => {
      const timers: FakeTimerScheduler = new FakeTimerScheduler();
      const state: StatsHostState = new StatsHostState();
      state.sortMode = SongSortMode.PLAY_COUNT;
      const scheduler: StatsSortScheduler = new StatsSortScheduler(makeStatsHost(state), timers);
      scheduler.onStatsChanged(false);
      expect(timers.pending.size).assertEqual(0);
      state.sortMode = SongSortMode.TITLE;
      scheduler.onStatsChanged(true);
      expect(timers.pending.size).assertEqual(0);
    });

    it('lyrics_signals_schedules_retries_and_dispose_cancels', 0, () => {
      const timers: FakeTimerScheduler = new FakeTimerScheduler();
      const state: LyricsSignalState = new LyricsSignalState();
      const controller: LyricsUiSignalController =
        new LyricsUiSignalController(makeLyricsSignalHost(state), timers);
      controller.refreshAfterForeground(true);
      expect(state.recenterSeq).assertEqual(1);
      expect(state.rebuildSeq).assertEqual(1);
      expect(timers.pending.size).assertEqual(2);
      timers.runAll();
      expect(state.recenterSeq).assertEqual(3);
      expect(timers.pending.size).assertEqual(0);

      controller.refreshAfterForeground(false);
      expect(timers.pending.size).assertEqual(2);
      controller.dispose();
      expect(timers.pending.size).assertEqual(0);
      timers.runAll();
      expect(state.recenterSeq).assertEqual(4);
    });

    it('lyrics_signals_replaces_previous_retry_timers', 0, () => {
      const timers: FakeTimerScheduler = new FakeTimerScheduler();
      const state: LyricsSignalState = new LyricsSignalState();
      const controller: LyricsUiSignalController =
        new LyricsUiSignalController(makeLyricsSignalHost(state), timers);
      controller.refreshAfterForeground(false);
      controller.refreshAfterForeground(false);
      expect(timers.pending.size).assertEqual(2);
      expect(timers.clearedIds.length).assertEqual(2);
      expect(state.recenterSeq).assertEqual(2);
    });

    it('folder_auto_sync_schedule_runs_and_reset_cancels', 0, () => {
      const timers: FakeTimerScheduler = new FakeTimerScheduler();
      const state: MusicFolderAutoState = new MusicFolderAutoState();
      const uri: string = 'uri://folder';
      state.autoKeys = [MusicFolderService.dedupKey(uri)];
      const scheduler: MusicFolderAutoSyncScheduler =
        new MusicFolderAutoSyncScheduler(new FakeSettings(), makeFolderHost(state), timers, (): number => 20000);
      scheduler.schedule();
      expect(timers.pending.size).assertEqual(1);
      scheduler.reset();
      expect(timers.pending.size).assertEqual(0);

      scheduler.schedule();
      timers.runLast();
      expect(state.syncCalls.length).assertEqual(1);
      expect(state.syncCalls[0].length).assertEqual(1);
      expect(state.syncCalls[0][0]).assertEqual(uri);
    });

    it('folder_auto_sync_throttles_and_skips_busy_states', 0, () => {
      const timers: FakeTimerScheduler = new FakeTimerScheduler();
      const state: MusicFolderAutoState = new MusicFolderAutoState();
      const uri: string = 'uri://folder';
      state.autoKeys = [MusicFolderService.dedupKey(uri)];
      let now: number = 20000;
      const scheduler: MusicFolderAutoSyncScheduler = new MusicFolderAutoSyncScheduler(new FakeSettings(),
        makeFolderHost(state), timers, (): number => now);

      state.importing = true;
      scheduler.schedule();
      timers.runLast();
      expect(state.syncCalls.length).assertEqual(0);

      state.importing = false;
      scheduler.schedule();
      timers.runLast();
      expect(state.syncCalls.length).assertEqual(1);

      scheduler.schedule();
      timers.runLast();
      expect(state.syncCalls.length).assertEqual(1);

      now += AUTO_FOLDER_SYNC_MIN_INTERVAL_MS;
      scheduler.schedule();
      timers.runLast();
      expect(state.syncCalls.length).assertEqual(2);
    });

    it('folder_auto_sync_defers_until_initialized', 0, () => {
      const timers: FakeTimerScheduler = new FakeTimerScheduler();
      const state: MusicFolderAutoState = new MusicFolderAutoState();
      const uri: string = 'uri://folder';
      state.autoKeys = [MusicFolderService.dedupKey(uri)];
      const scheduler: MusicFolderAutoSyncScheduler =
        new MusicFolderAutoSyncScheduler(new FakeSettings(), makeFolderHost(state), timers, (): number => 20000);
      scheduler.deferUntilInitialized();
      expect(timers.pending.size).assertEqual(0);
      scheduler.flushPendingAfterInit();
      expect(timers.pending.size).assertEqual(1);
      timers.runLast();
      expect(state.syncCalls.length).assertEqual(1);
    });

    it('folder_auto_sync_keys_dual_read_and_write_new_key', 0, () => {
      const timers: FakeTimerScheduler = new FakeTimerScheduler();
      const state: MusicFolderAutoState = new MusicFolderAutoState();
      const settings: FakeSettings = new FakeSettings();
      const uri: string = 'uri://folder';
      const legacyKey: string = MusicFolderService.dedupKey(uri);
      settings.putString(LEGACY_AUTO_SYNC_FOLDER_KEYS_KEY, JSON.stringify([legacyKey]));
      const scheduler: MusicFolderAutoSyncScheduler = new MusicFolderAutoSyncScheduler(
        settings, makeFolderHost(state), timers, (): number => 20000);

      const keys: string[] = scheduler.loadKeys();
      expect(keys.length).assertEqual(1);
      expect(keys[0]).assertEqual(legacyKey);
      expect(settings.getString(MUSIC_FOLDER_AUTO_SYNC_KEYS_KEY, ''))
        .assertEqual(JSON.stringify([legacyKey]));

      const otherKey: string = MusicFolderService.dedupKey('uri://other');
      settings.putString(MUSIC_FOLDER_AUTO_SYNC_KEYS_KEY, JSON.stringify([otherKey]));
      const preferred: string[] = scheduler.loadKeys();
      expect(preferred.length).assertEqual(1);
      expect(preferred[0]).assertEqual(otherKey);

      settings.putString(MUSIC_FOLDER_AUTO_SYNC_KEYS_KEY, JSON.stringify([]));
      scheduler.setEnabled(uri, true);
      expect(settings.getString(MUSIC_FOLDER_AUTO_SYNC_KEYS_KEY, ''))
        .assertEqual(JSON.stringify([legacyKey]));
      expect(settings.getString(LEGACY_AUTO_SYNC_FOLDER_KEYS_KEY, ''))
        .assertEqual(JSON.stringify([legacyKey]));
    });
  });
}
