import { describe, expect, it } from '@ohos/hypium';
import { image } from '@kit.ImageKit';
import { Song } from '../main/ets/model/Song';
import { NasStreamSource } from '../main/ets/service/nas/NasStreamSource';
import { NasStreamMetadataResult } from '../main/ets/service/nas/NasStreamMetadataController';
import {
  applyContinuationMetadataResult, buildContinuationMetadataTarget, canApplyContinuationMetadata,
  cloneNasSong, ContinuationMetadataHost, ContinuationMetadataController
} from '../main/ets/viewmodel/controllers/ContinuationMetadataController';

function makeOnlineSong(id: string = 'nas:conn:/Music/song.flac'): Song {
  const song: Song = new Song();
  song.id = id;
  song.title = 'Snapshot Title';
  song.artist = 'Snapshot Artist';
  song.album = 'Snapshot Album';
  song.durationMs = 100000;
  song.size = 2048;
  song.sourcePath = '/Music/song.flac';
  song.folder = '/Music';
  song.remoteOnly = true;
  song.remoteConnectionId = 'conn';
  return song;
}

function makeResult(): NasStreamMetadataResult {
  const result: NasStreamMetadataResult = new NasStreamMetadataResult();
  result.title = 'Tag Title';
  result.artist = 'Tag Artist';
  result.album = 'Tag Album';
  result.durationMs = 180000;
  result.coverPath = '/cache/cover.jpg';
  return result;
}

class DeferredSource {
  promise: Promise<NasStreamSource | undefined>;
  private resolveFn: (value: NasStreamSource | undefined) => void =
    (value: NasStreamSource | undefined): void => {
    };

  constructor() {
    this.promise = new Promise<NasStreamSource | undefined>(
      (resolve: (value: NasStreamSource | undefined) => void): void => {
        this.resolveFn = resolve;
      });
  }

  resolve(value: NasStreamSource | undefined): void {
    this.resolveFn(value);
  }
}

class MetadataState {
  resolveCalls: number = 0;
  appliedSongs: Song[] = [];
  currentSong: Song | undefined = undefined;
  resolveResult: NasStreamSource | undefined = undefined;
  deferred: DeferredSource | undefined = undefined;
}

function makeHost(state: MetadataState): ContinuationMetadataHost {
  const host: ContinuationMetadataHost = {
    resolveSource: (connectionId: string, remotePath: string): Promise<NasStreamSource | undefined> => {
      state.resolveCalls++;
      if (state.deferred !== undefined) {
        return state.deferred.promise;
      }
      return Promise.resolve(state.resolveResult);
    },
    saveCover: (songId: string, pixelMap: image.PixelMap): Promise<string> => Promise.resolve(''),
    currentNasSong: (): Song | undefined => state.currentSong,
    onMetadataApplied: (song: Song): void => {
      state.appliedSongs.push(song);
    }
  };
  return host;
}

async function flushAsync(): Promise<void> {
  await Promise.resolve();
  await Promise.resolve();
  await Promise.resolve();
  await Promise.resolve();
}

export default function continuationMetadataTest() {
  describe('continuation_metadata_rules', () => {
    it('builds_target_from_online_song', 0, () => {
      const song: Song = makeOnlineSong();
      const target = buildContinuationMetadataTarget(song);
      expect(target.songId).assertEqual(song.id);
      expect(target.connectionId).assertEqual('conn');
      expect(target.remotePath).assertEqual('/Music/song.flac');
      expect(target.size).assertEqual(2048);
      expect(target.modifiedAt).assertEqual(0);
      expect(target.fallbackTitle).assertEqual('Snapshot Title');
      expect(target.fallbackArtist).assertEqual('Snapshot Artist');
      expect(target.fallbackAlbum).assertEqual('Snapshot Album');
    });

    it('applies_non_empty_result_and_keeps_snapshot_on_empty_fields', 0, () => {
      const song: Song = makeOnlineSong();
      expect(applyContinuationMetadataResult(song, makeResult())).assertTrue();
      expect(song.title).assertEqual('Tag Title');
      expect(song.artist).assertEqual('Tag Artist');
      expect(song.album).assertEqual('Tag Album');
      expect(song.durationMs).assertEqual(180000);
      expect(song.coverPath).assertEqual('/cache/cover.jpg');
      const empty: NasStreamMetadataResult = new NasStreamMetadataResult();
      empty.title = 'Only Title';
      expect(applyContinuationMetadataResult(song, empty)).assertTrue();
      expect(song.title).assertEqual('Only Title');
      expect(song.artist).assertEqual('Tag Artist');
      expect(song.album).assertEqual('Tag Album');
      expect(song.durationMs).assertEqual(180000);
      expect(song.coverPath).assertEqual('/cache/cover.jpg');
    });

    it('reports_unchanged_for_empty_or_same_result', 0, () => {
      const song: Song = makeOnlineSong();
      const empty: NasStreamMetadataResult = new NasStreamMetadataResult();
      empty.durationMs = 0;
      expect(applyContinuationMetadataResult(song, empty)).assertFalse();
      expect(song.title).assertEqual('Snapshot Title');
      expect(song.durationMs).assertEqual(100000);
      expect(song.coverPath).assertEqual('');
      const same: NasStreamMetadataResult = new NasStreamMetadataResult();
      same.title = 'Snapshot Title';
      same.artist = 'Snapshot Artist';
      same.album = 'Snapshot Album';
      same.durationMs = 100000;
      expect(applyContinuationMetadataResult(song, same)).assertFalse();
    });

    it('clones_all_online_song_fields_with_new_reference', 0, () => {
      const song: Song = makeOnlineSong();
      song.filePath = '/tmp/a.flac';
      song.coverPath = '/cache/a.jpg';
      song.addedAt = 11;
      song.sourceFolder = 'folder';
      song.modifiedAt = 22;
      song.contentHash = 'v1:1:abc';
      song.loudnessGainDb = -3.5;
      song.loudnessPeak = 0.9;
      song.loudnessReady = true;
      song.loudnessSource = 'measured-v2';
      song.cloudOnly = false;
      song.cloudPath = 'audio/a.flac';
      song.trackNo = 7;
      const copy: Song = cloneNasSong(song);
      expect(copy === song).assertFalse();
      expect(copy.id).assertEqual(song.id);
      expect(copy.title).assertEqual(song.title);
      expect(copy.artist).assertEqual(song.artist);
      expect(copy.album).assertEqual(song.album);
      expect(copy.durationMs).assertEqual(song.durationMs);
      expect(copy.filePath).assertEqual(song.filePath);
      expect(copy.coverPath).assertEqual(song.coverPath);
      expect(copy.addedAt).assertEqual(song.addedAt);
      expect(copy.sourceFolder).assertEqual(song.sourceFolder);
      expect(copy.sourcePath).assertEqual(song.sourcePath);
      expect(copy.folder).assertEqual(song.folder);
      expect(copy.size).assertEqual(song.size);
      expect(copy.modifiedAt).assertEqual(song.modifiedAt);
      expect(copy.contentHash).assertEqual(song.contentHash);
      expect(copy.loudnessGainDb).assertEqual(song.loudnessGainDb);
      expect(copy.loudnessPeak).assertEqual(song.loudnessPeak);
      expect(copy.loudnessReady).assertEqual(song.loudnessReady);
      expect(copy.loudnessSource).assertEqual(song.loudnessSource);
      expect(copy.cloudOnly).assertEqual(song.cloudOnly);
      expect(copy.cloudPath).assertEqual(song.cloudPath);
      expect(copy.trackNo).assertEqual(song.trackNo);
      expect(copy.remoteOnly).assertEqual(song.remoteOnly);
      expect(copy.remoteConnectionId).assertEqual(song.remoteConnectionId);
    });

    it('validates_only_current_requested_online_song', 0, () => {
      expect(canApplyContinuationMetadata('a', 'a', 'a')).assertTrue();
      expect(canApplyContinuationMetadata('', 'a', 'a')).assertFalse();
      expect(canApplyContinuationMetadata('a', 'b', 'b')).assertFalse();
      expect(canApplyContinuationMetadata('a', 'a', 'b')).assertFalse();
    });
  });

  describe('continuation_metadata_controller', () => {
    it('ignores_invalid_song_without_resolving_source', 0, async () => {
      const state: MetadataState = new MetadataState();
      const controller: ContinuationMetadataController =
        new ContinuationMetadataController(makeHost(state));
      const local: Song = makeOnlineSong('local');
      local.remoteOnly = false;
      controller.request(local);
      const noPath: Song = makeOnlineSong('no-path');
      noPath.sourcePath = '';
      controller.request(noPath);
      await flushAsync();
      expect(state.resolveCalls).assertEqual(0);
      expect(state.appliedSongs.length).assertEqual(0);
    });

    it('fails_silently_when_source_unavailable', 0, async () => {
      const state: MetadataState = new MetadataState();
      const song: Song = makeOnlineSong();
      state.currentSong = song;
      state.resolveResult = undefined;
      const controller: ContinuationMetadataController =
        new ContinuationMetadataController(makeHost(state));
      controller.request(song);
      await flushAsync();
      expect(state.resolveCalls).assertEqual(1);
      expect(state.appliedSongs.length).assertEqual(0);
      expect(song.title).assertEqual('Snapshot Title');
    });

    it('drops_late_result_after_cancel', 0, async () => {
      const state: MetadataState = new MetadataState();
      const song: Song = makeOnlineSong();
      state.currentSong = song;
      state.deferred = new DeferredSource();
      const controller: ContinuationMetadataController =
        new ContinuationMetadataController(makeHost(state));
      controller.request(song);
      controller.cancel();
      state.deferred.resolve(undefined);
      await flushAsync();
      expect(state.resolveCalls).assertEqual(1);
      expect(state.appliedSongs.length).assertEqual(0);
      expect(song.title).assertEqual('Snapshot Title');
    });
  });
}
