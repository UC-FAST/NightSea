import { describe, expect, it } from '@ohos/hypium';
import { relationalStore } from '@kit.ArkData';
import { TimerScheduler } from '../main/ets/common/TimerScheduler';
import {
  CloudChangeWatcher, CloudChangeWatcherDeps
} from '../main/ets/service/cloud/CloudChangeWatcher';

class WatcherState {
  syncing: boolean = false;
  enabled: boolean = true;
  context: string | undefined = 'ctx';
  pulledContexts: string[] = [];
  pulledTables: string[][] = [];
}

class FakeWatcherTimers implements TimerScheduler {
  private nextId: number = 1;
  pending: Map<number, () => void> = new Map<number, () => void>();
  lastId: number = -1;

  setTimeout(handler: () => void, delayMs: number): number {
    const id: number = this.nextId++;
    this.pending.set(id, handler);
    this.lastId = id;
    return id;
  }

  clearTimeout(id: number): void {
    this.pending.delete(id);
  }

  runLast(): void {
    const handler: (() => void) | undefined = this.pending.get(this.lastId);
    if (handler === undefined) {
      return;
    }
    this.pending.delete(this.lastId);
    handler();
  }
}

function makeWatcher(state: WatcherState, timers: FakeWatcherTimers): CloudChangeWatcher<string> {
  const deps: CloudChangeWatcherDeps<string> = {
    getStore: (): relationalStore.RdbStore | undefined => undefined,
    isSyncing: (): boolean => state.syncing,
    isEnabled: (): boolean => state.enabled,
    getContext: (): string | undefined => state.context,
    autoPull: (context: string, tables: string[]): void => {
      state.pulledContexts.push(context);
      state.pulledTables.push(tables.slice());
    }
  };
  return new CloudChangeWatcher<string>(deps, timers);
}

export default function cloudChangeWatcherTest() {
  describe('CloudChangeWatcher', () => {
    it('keeps_change_during_sync_and_pulls_after', 0, () => {
      const state: WatcherState = new WatcherState();
      const timers: FakeWatcherTimers = new FakeWatcherTimers();
      state.syncing = true;
      const watcher: CloudChangeWatcher<string> = makeWatcher(state, timers);
      watcher.onTablesChanged(['playlists']);
      expect(state.pulledTables.length).assertEqual(0);
      expect(timers.pending.size).assertEqual(1);
      timers.runLast();
      expect(state.pulledTables.length).assertEqual(0);
      expect(timers.pending.size).assertEqual(1);
      state.syncing = false;
      timers.runLast();
      expect(state.pulledTables.length).assertEqual(1);
      expect(state.pulledTables[0].length).assertEqual(1);
      expect(state.pulledTables[0][0]).assertEqual('playlists');
      expect(state.pulledContexts[0]).assertEqual('ctx');
      watcher.dispose();
    });

    it('drops_change_in_suppressed_echo_window', 0, () => {
      const state: WatcherState = new WatcherState();
      const timers: FakeWatcherTimers = new FakeWatcherTimers();
      const watcher: CloudChangeWatcher<string> = makeWatcher(state, timers);
      watcher.suppressFor(60000, false);
      watcher.onTablesChanged(['songmeta']);
      expect(timers.pending.size).assertEqual(0);
      expect(state.pulledTables.length).assertEqual(0);
      watcher.dispose();
    });

    it('dispose_cancels_pending_pull', 0, () => {
      const state: WatcherState = new WatcherState();
      const timers: FakeWatcherTimers = new FakeWatcherTimers();
      state.syncing = true;
      const watcher: CloudChangeWatcher<string> = makeWatcher(state, timers);
      watcher.onTablesChanged(['songfiles']);
      expect(timers.pending.size).assertEqual(1);
      watcher.dispose();
      expect(timers.pending.size).assertEqual(0);
      state.syncing = false;
      expect(state.pulledTables.length).assertEqual(0);
    });
  });
}
