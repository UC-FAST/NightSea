import { describe, expect, it } from '@ohos/hypium';
import { CoverFileRow } from '../main/ets/model/CoverFileRow';
import { SongFileRow } from '../main/ets/model/SongFileRow';
import { SongMetaRow } from '../main/ets/model/SongMetaRow';
import { CloudSyncPhase } from '../main/ets/model/CloudSyncState';
import {
  CloudUploadJournal, CloudUploadJournalCloud, CloudUploadJournalHost, CloudUploadJournalStore
} from '../main/ets/viewmodel/controllers/CloudUploadJournal';

class TestUploadContext {
  name: string = 'test-context';
}

class JournalStoreState {
  strings: Map<string, string> = new Map<string, string>();
  booleans: Map<string, boolean> = new Map<string, boolean>();
  removedFiles: string[] = [];
  removedContexts: TestUploadContext[] = [];
}

function makeJournalStore(state: JournalStoreState): CloudUploadJournalStore<TestUploadContext> {
  const store: CloudUploadJournalStore<TestUploadContext> = {
    getString: (key: string, defValue: string): string => {
      const value: string | undefined = state.strings.get(key);
      return value !== undefined ? value : defValue;
    },
    putString: (key: string, value: string): void => {
      state.strings.set(key, value);
    },
    getBoolean: (key: string, defValue: boolean): boolean => {
      const value: boolean | undefined = state.booleans.get(key);
      return value !== undefined ? value : defValue;
    },
    putBoolean: (key: string, value: boolean): void => {
      state.booleans.set(key, value);
    },
    removeCloudFile: (context: TestUploadContext, cloudPath: string): void => {
      state.removedContexts.push(context);
      state.removedFiles.push(cloudPath);
    }
  };
  return store;
}

class FakeJournalCloud implements CloudUploadJournalCloud<TestUploadContext> {
  calls: string[] = [];
  failOnFiles: boolean = false;
  hasTablesValue: boolean = true;
  phaseValue: CloudSyncPhase = CloudSyncPhase.SUCCESS;
  lastSyncHasFiles: boolean = true;
  startFileSyncCalls: number = 0;
  songFiles: SongFileRow[] = [];
  songMetas: SongMetaRow[] = [];
  coverFiles: CoverFileRow[] = [];

  deleteCoverFiles(context: TestUploadContext, songKeys: string[]): Promise<void> {
    this.calls.push(`cover:${songKeys.join(',')}`);
    return Promise.resolve();
  }

  deleteSongMetaRows(context: TestUploadContext, songKeys: string[]): Promise<void> {
    this.calls.push(`meta:${songKeys.join(',')}`);
    return Promise.resolve();
  }

  deleteSongFiles(context: TestUploadContext, songKeys: string[]): Promise<void> {
    this.calls.push(`files:${songKeys.join(',')}`);
    if (this.failOnFiles) {
      return Promise.reject(new Error('delete files failed'));
    }
    return Promise.resolve();
  }

  syncNow(context: TestUploadContext): Promise<void> {
    this.calls.push('syncNow');
    return Promise.resolve();
  }

  querySongFiles(): Promise<SongFileRow[]> {
    return Promise.resolve(this.songFiles);
  }

  querySongMeta(): Promise<SongMetaRow[]> {
    return Promise.resolve(this.songMetas);
  }

  queryCoverFiles(): Promise<CoverFileRow[]> {
    return Promise.resolve(this.coverFiles);
  }

  hasTables(): boolean {
    return this.hasTablesValue;
  }

  phase(): CloudSyncPhase {
    return this.phaseValue;
  }

  didLastSyncInclude(table: string): boolean {
    return this.lastSyncHasFiles;
  }

  startFileSync(): void {
    this.startFileSyncCalls++;
    this.calls.push('startFileSync');
  }
}

class JournalHostState {
  context: TestUploadContext | undefined = new TestUploadContext();
  loggedIn: boolean = true;
}

function makeJournalHost(state: JournalHostState): CloudUploadJournalHost<TestUploadContext> {
  const host: CloudUploadJournalHost<TestUploadContext> = {
    getContext: (): TestUploadContext | undefined => state.context,
    cloudAccountLoggedIn: (): boolean => state.loggedIn
  };
  return host;
}

function fileRow(songKey: string, cloudPath: string): SongFileRow {
  const row: SongFileRow = new SongFileRow();
  row.songKey = songKey;
  row.cloudPath = cloudPath;
  return row;
}

function metaRow(songKey: string): SongMetaRow {
  const row: SongMetaRow = new SongMetaRow();
  row.songKey = songKey;
  return row;
}

function coverRow(songKey: string): CoverFileRow {
  const row: CoverFileRow = new CoverFileRow();
  row.songKey = songKey;
  return row;
}

export default function cloudUploadJournalTest() {
  describe('cloud_upload_journal', () => {
    it('rollback_deletes_in_order_and_clears_pending', 0, async () => {
      const storeState: JournalStoreState = new JournalStoreState();
      const cloud: FakeJournalCloud = new FakeJournalCloud();
      const hostState: JournalHostState = new JournalHostState();
      const journal: CloudUploadJournal<TestUploadContext> =
        new CloudUploadJournal<TestUploadContext>(makeJournalStore(storeState), cloud,
          makeJournalHost(hostState));
      journal.savePendingUploads([fileRow('k1', 'cloud/k1.mp3')]);
      await journal.rollbackNewUploads(new TestUploadContext(), [fileRow('k1', 'cloud/k1.mp3')], ['k1']);
      expect(cloud.calls.join('|')).assertEqual('cover:k1|meta:k1|files:k1|startFileSync|syncNow');
      expect(storeState.removedFiles.join('|')).assertEqual('cloud/k1.mp3');
      expect(cloud.startFileSyncCalls).assertEqual(1);
      const remaining: string = storeState.strings.get('cloudPendingUpload') ?? 'unset';
      expect(remaining).assertEqual('');
    });

    it('rollback_keeps_pending_keys_when_delete_fails', 0, async () => {
      const storeState: JournalStoreState = new JournalStoreState();
      const cloud: FakeJournalCloud = new FakeJournalCloud();
      cloud.failOnFiles = true;
      const journal: CloudUploadJournal<TestUploadContext> =
        new CloudUploadJournal<TestUploadContext>(makeJournalStore(storeState), cloud,
          makeJournalHost(new JournalHostState()));
      journal.savePendingUploads([fileRow('k1', 'cloud/k1.mp3')]);
      await journal.rollbackNewUploads(new TestUploadContext(), [fileRow('k1', 'cloud/k1.mp3')], ['k1']);
      const remaining: string = storeState.strings.get('cloudPendingUpload') ?? '';
      expect(remaining.indexOf('k1') >= 0).assertTrue();
      expect(cloud.startFileSyncCalls).assertEqual(0);
    });

    it('recover_skips_without_context_table_or_success_phase', 0, async () => {
      const storeState: JournalStoreState = new JournalStoreState();
      const cloud: FakeJournalCloud = new FakeJournalCloud();
      const hostState: JournalHostState = new JournalHostState();
      const journal: CloudUploadJournal<TestUploadContext> =
        new CloudUploadJournal<TestUploadContext>(makeJournalStore(storeState), cloud,
          makeJournalHost(hostState));
      journal.savePendingUploads([fileRow('k1', 'cloud/k1.mp3')]);

      hostState.context = undefined;
      await journal.cleanupAbandonedUploads();
      expect(cloud.calls.length).assertEqual(0);

      hostState.context = new TestUploadContext();
      cloud.phaseValue = CloudSyncPhase.FAILED;
      await journal.cleanupAbandonedUploads();
      expect(cloud.calls.length).assertEqual(0);

      cloud.phaseValue = CloudSyncPhase.SUCCESS;
      cloud.hasTablesValue = false;
      await journal.cleanupAbandonedUploads();
      expect(cloud.calls.length).assertEqual(0);
      const stillPending: string = storeState.strings.get('cloudPendingUpload') ?? '';
      expect(stillPending.indexOf('k1') >= 0).assertTrue();
    });

    it('recover_cleans_orphan_pending_keys_and_clears_pending', 0, async () => {
      const storeState: JournalStoreState = new JournalStoreState();
      const cloud: FakeJournalCloud = new FakeJournalCloud();
      const journal: CloudUploadJournal<TestUploadContext> =
        new CloudUploadJournal<TestUploadContext>(makeJournalStore(storeState), cloud,
          makeJournalHost(new JournalHostState()));
      journal.savePendingUploads([fileRow('k1', 'cloud/k1.mp3')]);
      await journal.cleanupAbandonedUploads();
      expect(cloud.calls.join('|')).assertEqual('cover:k1|meta:k1|files:k1|startFileSync|syncNow');
      expect(storeState.removedFiles.join('|')).assertEqual('cloud/k1.mp3');
      const pending: string = storeState.strings.get('cloudPendingUpload') ?? 'unset';
      expect(pending).assertEqual('');
    });

    it('reconcile_orphans_runs_once_when_eligible', 0, async () => {
      const storeState: JournalStoreState = new JournalStoreState();
      const cloud: FakeJournalCloud = new FakeJournalCloud();
      cloud.songFiles = [fileRow('live', 'cloud/live.mp3')];
      cloud.songMetas = [metaRow('live')];
      cloud.coverFiles = [coverRow('live'), coverRow('dead-cover')];
      const journal: CloudUploadJournal<TestUploadContext> =
        new CloudUploadJournal<TestUploadContext>(makeJournalStore(storeState), cloud,
          makeJournalHost(new JournalHostState()));
      cloud.lastSyncHasFiles = false;
      await journal.deleteOrphanCloudArtifactsOnce();
      expect(cloud.calls.length).assertEqual(0);

      cloud.lastSyncHasFiles = true;
      await journal.deleteOrphanCloudArtifactsOnce();
      expect(cloud.calls.join('|')).assertEqual('cover:dead-cover|meta:dead-cover|syncNow');
      expect(storeState.booleans.get('cloudOrphanCleanupDoneV1')).assertTrue();

      await journal.deleteOrphanCloudArtifactsOnce();
      expect(cloud.calls.length).assertEqual(3);
    });
  });
}
