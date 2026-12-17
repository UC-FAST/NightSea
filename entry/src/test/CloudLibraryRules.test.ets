import { describe, expect, it } from '@ohos/hypium';
import { Song } from '../main/ets/model/Song';
import { FAVORITE_PLAYLIST_ID } from '../main/ets/model/Playlist';
import { SongMetaRow } from '../main/ets/model/SongMetaRow';
import { SongFileRow } from '../main/ets/model/SongFileRow';
import { CoverFileRow } from '../main/ets/model/CoverFileRow';
import { CloudBadgeUiState } from '../main/ets/model/CloudBadgeUiState';
import { CloudSyncBadgeState } from '../main/ets/model/CloudSyncBadgeState';
import { SONG_DELETED_MARKER } from '../main/ets/service/cloud/CloudSongTombstone';
import {
  addPendingKeys, addUploadingKeys, buildContinuationCandidates, CloudAudioReconcilePlan, CloudFileSummary,
  CloudMetaKeySets, collectCloudFileCleanupKeys, collectDeletedMetaKeys, collectSongFileKeys, copyCloudBadge,
  DeletedSongsPlan, partitionSongMetaKeys, planCloudAudioReconcile, planDeletedSongsReconcile,
  resolveNasConnectionBadge, resolvePlaylistCloudBadge, resolveSongCloudBadge, retainUploadingKeys,
  selectMetaOnlyCloudPathClears, summarizeCloudFiles
} from '../main/ets/viewmodel/controllers/CloudLibraryRules';

function song(id: string, key: string, cloudOnly: boolean, cloudPath: string): Song {
  const s: Song = new Song();
  s.id = id;
  s.contentHash = key;
  s.cloudOnly = cloudOnly;
  s.cloudPath = cloudPath;
  return s;
}

function meta(key: string, deleted: boolean): SongMetaRow {
  const m: SongMetaRow = new SongMetaRow();
  m.songKey = key;
  m.title = `t-${key}`;
  m.contentHash = deleted ? SONG_DELETED_MARKER : '';
  return m;
}

function file(key: string, size: number, cloudPath: string): SongFileRow {
  const f: SongFileRow = new SongFileRow();
  f.songKey = key;
  f.sizeBytes = size;
  f.cloudPath = cloudPath;
  return f;
}

function cover(key: string, size: number): CoverFileRow {
  const c: CoverFileRow = new CoverFileRow();
  c.songKey = key;
  c.sizeBytes = size;
  return c;
}

function setOf(items: string[]): Set<string> {
  return new Set<string>(items);
}

function ids(songs: Song[]): string {
  return songs.map((s: Song): string => s.id).join(',');
}

export default function cloudLibraryRulesTest() {
  describe('cloud_library_rules', () => {
    it('copy_badge_reuses_set_references', 0, () => {
      const current: CloudBadgeUiState = new CloudBadgeUiState();
      current.songFileKeys = setOf(['a']);
      current.syncing = true;
      current.nasConnectionStatusReady = true;
      const next: CloudBadgeUiState = copyCloudBadge(current);
      expect(next === current).assertFalse();
      expect(next.songFileKeys === current.songFileKeys).assertTrue();
      expect(next.pendingNasConnectionKeys === current.pendingNasConnectionKeys).assertTrue();
      expect(next.syncing).assertTrue();
      expect(next.nasConnectionStatusReady).assertTrue();
    });

    it('song_badge_from_snapshot', 0, () => {
      const badge: CloudBadgeUiState = new CloudBadgeUiState();
      badge.songUploadingKeys = setOf(['up']);
      expect(resolveSongCloudBadge(song('1', 'up', false, ''), badge)).assertEqual(CloudSyncBadgeState.UPLOADING);
      expect(resolveSongCloudBadge(song('2', 'x', false, ''), badge)).assertEqual(CloudSyncBadgeState.LOADING);
      badge.songStatusReady = true;
      badge.songFileKeys = setOf(['both']);
      expect(resolveSongCloudBadge(song('3', 'c', true, 'p'), badge)).assertEqual(CloudSyncBadgeState.UPLOADED);
      expect(resolveSongCloudBadge(song('4', 'both', false, ''), badge))
        .assertEqual(CloudSyncBadgeState.CLOUD_AND_LOCAL);
      expect(resolveSongCloudBadge(song('5', 'local', false, ''), badge))
        .assertEqual(CloudSyncBadgeState.NOT_UPLOADED);
    });

    it('playlist_and_nas_badge_from_snapshot', 0, () => {
      const badge: CloudBadgeUiState = new CloudBadgeUiState();
      expect(resolvePlaylistCloudBadge('p1', badge)).assertEqual(CloudSyncBadgeState.LOADING);
      badge.playlistMemberStatusReady = true;
      expect(resolvePlaylistCloudBadge(FAVORITE_PLAYLIST_ID, badge)).assertEqual(CloudSyncBadgeState.UPLOADED);
      badge.pendingPlaylistMemberKeys = setOf([FAVORITE_PLAYLIST_ID]);
      expect(resolvePlaylistCloudBadge(FAVORITE_PLAYLIST_ID, badge))
        .assertEqual(CloudSyncBadgeState.UPLOADING);
      badge.pendingPlaylistMemberKeys = new Set<string>();
      expect(resolvePlaylistCloudBadge('p1', badge)).assertEqual(CloudSyncBadgeState.LOADING);
      badge.playlistStatusReady = true;
      badge.playlistKeys = setOf(['p1']);
      badge.pendingPlaylistMemberKeys = setOf(['p2']);
      expect(resolvePlaylistCloudBadge('p1', badge)).assertEqual(CloudSyncBadgeState.UPLOADED);
      expect(resolvePlaylistCloudBadge('p2', badge)).assertEqual(CloudSyncBadgeState.UPLOADING);
      expect(resolvePlaylistCloudBadge('p3', badge)).assertEqual(CloudSyncBadgeState.NOT_UPLOADED);
      expect(resolveNasConnectionBadge('n1', badge)).assertEqual(CloudSyncBadgeState.LOADING);
      badge.nasConnectionStatusReady = true;
      badge.nasConnectionKeys = setOf(['n1']);
      badge.pendingNasConnectionKeys = setOf(['n2']);
      expect(resolveNasConnectionBadge('n1', badge)).assertEqual(CloudSyncBadgeState.UPLOADED);
      expect(resolveNasConnectionBadge('n2', badge)).assertEqual(CloudSyncBadgeState.UPLOADING);
    });

    it('pending_and_uploading_keys_only_change_when_new', 0, () => {
      const current: Set<string> = setOf(['a']);
      expect(addPendingKeys(current, ['a', '']) === undefined).assertTrue();
      const next: Set<string> | undefined = addPendingKeys(current, ['b']);
      expect(next !== undefined && next.has('b') && next.has('a')).assertTrue();
      expect(current.has('b')).assertFalse();
      const rows: SongFileRow[] = [file('done', 1, ''), file('', 1, ''), file('new', 1, '')];
      const up: Set<string> | undefined = addUploadingKeys(setOf(['done']), setOf(['old']), rows);
      expect(up !== undefined && up.has('new') && up.has('old') && !up.has('done')).assertTrue();
      expect(addUploadingKeys(setOf(['done']), setOf(['new']), rows) === undefined).assertTrue();
    });

    it('summarize_cloud_files_counts_audio_and_cover_bytes', 0, () => {
      const summary: CloudFileSummary = summarizeCloudFiles(
        [file('a', 100, ''), file('b', -5, ''), file('gone', 50, ''), file('', 9, '')],
        [cover('a', 10), cover('gone', 7)], setOf(['gone']));
      expect(summary.count).assertEqual(2);
      expect(summary.bytes).assertEqual(110);
      expect(summary.fileKeys.has('gone')).assertFalse();
      const uploading: Set<string> = retainUploadingKeys(setOf(['a', 'c']), summary.fileKeys);
      expect(uploading.has('a')).assertFalse();
      expect(uploading.has('c')).assertTrue();
    });

    it('meta_and_file_key_partition', 0, () => {
      const metas: SongMetaRow[] = [meta('a', false), meta('d', true), meta('', true), meta('', false)];
      const sets: CloudMetaKeySets = partitionSongMetaKeys(metas);
      expect(sets.liveKeys.size).assertEqual(1);
      expect(sets.deletedKeys.size).assertEqual(1);
      expect(sets.deletedKeys.has('d')).assertTrue();
      expect(collectDeletedMetaKeys(metas).size).assertEqual(1);
      expect(collectSongFileKeys([file('x', 0, ''), file('', 0, '')]).size).assertEqual(1);
    });

    it('deleted_songs_plan_keeps_local_copies', 0, () => {
      const songs: Song[] = [
        song('tombCloud', 'd1', true, 'p'),
        song('tombLocal', 'd2', false, 'p'),
        song('tombLocalNoPath', 'd3', false, ''),
        song('missingCloud', 'm', true, 'p'),
        song('missingLocal', 'm2', false, 'p'),
        song('live', 'live', true, 'p')
      ];
      const plan: DeletedSongsPlan = planDeletedSongsReconcile(songs, setOf(['live']), setOf(['d1', 'd2', 'd3']));
      expect(plan.staleIds.join(',')).assertEqual('tombCloud,missingCloud');
      expect(plan.staleKeys.join(',')).assertEqual('d1,m');
      expect(plan.keptLocalCount).assertEqual(2);
      expect(ids(plan.clearCloudPathSongs)).assertEqual('tombLocal');
      expect(songs[1].cloudPath).assertEqual('p');
      const cleanup: string[] = collectCloudFileCleanupKeys(plan.staleKeys, setOf(['d1', 'd2', 'd3']),
        setOf(['d1', 'd2']));
      expect(cleanup.join(',')).assertEqual('d1,m,d2');
    });

    it('cloud_audio_plan_and_meta_only_clears', 0, () => {
      const songs: Song[] = [
        song('hasFile', 'f', true, 'p'),
        song('cloudNoFile', 'c', true, 'p'),
        song('tombLocal', 'd', false, 'p'),
        song('metaLocal', 'm', false, 'p'),
        song('noPath', 'n', false, '')
      ];
      const plan: CloudAudioReconcilePlan = planCloudAudioReconcile(songs, setOf(['f']), true, setOf(['d']));
      expect(plan.cloudOnlyRemoveIds.join(',')).assertEqual('cloudNoFile');
      expect(ids(plan.clearCloudPathSongs)).assertEqual('tombLocal');
      const noMeta: CloudAudioReconcilePlan = planCloudAudioReconcile(songs, setOf(['f']), false, setOf(['d']));
      expect(noMeta.clearCloudPathSongs.length).assertEqual(0);
      const cleared: Song[] = selectMetaOnlyCloudPathClears(songs, setOf(['f']), setOf(['m', 'n', 'c', 'f']));
      expect(ids(cleared)).assertEqual('metaLocal');
    });

    it('continuation_candidates_need_path_and_live_meta', 0, () => {
      let calls: number = 0;
      const candidates: Song[] = buildContinuationCandidates(
        [meta('a', false), meta('d', true), meta('b', false)],
        [file('a', 1, 'audio/a.mp3'), file('d', 1, 'audio/d.mp3'), file('b', 1, ''), file('z', 1, 'audio/z.mp3')],
        (): number => {
          calls++;
          return 1000;
        });
      expect(candidates.length).assertEqual(1);
      expect(candidates[0].cloudOnly).assertTrue();
      expect(candidates[0].cloudPath).assertEqual('audio/a.mp3');
      expect(calls).assertEqual(1);
    });
  });
}
