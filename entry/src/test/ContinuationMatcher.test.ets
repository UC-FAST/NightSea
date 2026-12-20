import { describe, expect, it } from '@ohos/hypium';
import { Song } from '../main/ets/model/Song';
import { ContinuationSnapshot } from '../main/ets/model/ContinuationSnapshot';
import { ContinuationMatcher } from '../main/ets/viewmodel/controllers/ContinuationMatcher';

function makeSong(id: string, title: string, contentHash: string, size: number, durationMs: number): Song {
  const song: Song = new Song();
  song.id = id;
  song.title = title;
  song.contentHash = contentHash;
  song.size = size;
  song.durationMs = durationMs;
  return song;
}

function makeSnapshot(title: string, contentHash: string, size: number, durationMs: number): ContinuationSnapshot {
  const snapshot: ContinuationSnapshot = new ContinuationSnapshot();
  snapshot.songId = 'source-id';
  snapshot.title = title;
  snapshot.contentHash = contentHash;
  snapshot.size = size;
  snapshot.durationMs = durationMs;
  snapshot.positionMs = 30000;
  snapshot.playing = true;
  return snapshot;
}

function makeMatcher(songs: Song[], blocklistIds: string[] = []): ContinuationMatcher {
  return new ContinuationMatcher(
    (): Song[] => songs,
    (id: string): boolean => blocklistIds.indexOf(id) >= 0,
    (id: string): Song | undefined => songs.find((song: Song): boolean => song.id === id));
}

export default function continuationMatcherTest() {
  describe('ContinuationMatcher.resolveIn', () => {
    it('matches_cloud_candidate_by_content_hash', 0, () => {
      const candidate: Song = makeSong('', 'Cloud Song', 'v1:1024:abcdef', 1024, 180000);
      const snapshot: ContinuationSnapshot =
        makeSnapshot('Renamed Song', 'v1:1024:abcdef', 2048, 200000);
      const matcher: ContinuationMatcher = makeMatcher([]);
      const matched: Song | undefined = matcher.resolveIn(snapshot, [candidate]);
      expect(matched !== undefined).assertTrue();
      if (matched !== undefined) {
        expect(matched.title).assertEqual('Cloud Song');
      }
    });

    it('matches_cloud_candidate_by_title_and_duration', 0, () => {
      const candidate: Song = makeSong('', 'Night Sea', '', 0, 180000);
      const snapshot: ContinuationSnapshot =
        makeSnapshot('Night Sea', '', 0, 181500);
      const matcher: ContinuationMatcher = makeMatcher([]);
      const matched: Song | undefined = matcher.resolveIn(snapshot, [candidate]);
      expect(matched !== undefined).assertTrue();
    });

    it('matches_cloud_candidate_by_size_and_duration', 0, () => {
      const candidate: Song = makeSong('', 'Different Title', '', 4096, 180000);
      const snapshot: ContinuationSnapshot =
        makeSnapshot('Unknown Title', '', 4096, 180000);
      const matcher: ContinuationMatcher = makeMatcher([]);
      const matched: Song | undefined = matcher.resolveIn(snapshot, [candidate]);
      expect(matched !== undefined).assertTrue();
    });

    it('returns_undefined_when_cloud_candidates_do_not_match', 0, () => {
      const candidate: Song = makeSong('', 'Different Title', '', 4096, 180000);
      const snapshot: ContinuationSnapshot =
        makeSnapshot('Other Title', '', 8192, 240000);
      const matcher: ContinuationMatcher = makeMatcher([]);
      expect(matcher.resolveIn(snapshot, [candidate]) === undefined).assertTrue();
    });

    it('skips_blocked_cloud_candidate', 0, () => {
      const candidate: Song = makeSong('cloud-1', 'Cloud Song', 'v1:1024:abcdef', 1024, 180000);
      const snapshot: ContinuationSnapshot =
        makeSnapshot('Cloud Song', 'v1:1024:abcdef', 1024, 180000);
      const matcher: ContinuationMatcher = makeMatcher([], ['cloud-1']);
      expect(matcher.resolveIn(snapshot, [candidate]) === undefined).assertTrue();
    });

    it('matches_source_path_across_legacy_and_remote_prefixes', 0, () => {
      const migrated: Song = makeSong('', '', '', 0, 0);
      migrated.sourcePath = 'remote://nas-1/Music/a.flac';
      const legacySnapshot: ContinuationSnapshot = makeSnapshot('', '', 0, 0);
      legacySnapshot.sourcePath = 'webdav://nas-1/Music/a.flac';
      const matched: Song | undefined = makeMatcher([migrated]).resolve(legacySnapshot);
      expect(matched === migrated).assertTrue();

      const legacy: Song = makeSong('', '', '', 0, 0);
      legacy.sourcePath = 'webdav://nas-2/Music/b.flac';
      const remoteSnapshot: ContinuationSnapshot = makeSnapshot('', '', 0, 0);
      remoteSnapshot.sourcePath = 'remote://nas-2/Music/b.flac';
      const reverseMatched: Song | undefined = makeMatcher([legacy]).resolve(remoteSnapshot);
      expect(reverseMatched === legacy).assertTrue();
    });
  });
}
