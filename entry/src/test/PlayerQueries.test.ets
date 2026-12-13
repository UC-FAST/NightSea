import { describe, expect, it } from '@ohos/hypium';
import { Song, SongSortMode } from '../main/ets/model/Song';
import { PlayStat } from '../main/ets/model/PlayStat';
import {
  derivePlaylistSongs, deriveQueueSongs, deriveSortedSongs, deriveVisibleSongs, nearestVisibleIndex
} from '../main/ets/viewmodel/PlayerQueries';

function makeSong(id: string, title: string, cloudOnly: boolean): Song {
  const song: Song = new Song();
  song.id = id;
  song.title = title;
  song.cloudOnly = cloudOnly;
  return song;
}

function idsOf(songs: Song[]): string[] {
  const ids: string[] = [];
  for (let i = 0; i < songs.length; i++) {
    ids.push(songs[i].id);
  }
  return ids;
}

function songById(songs: Song[], id: string): Song | undefined {
  for (let i = 0; i < songs.length; i++) {
    if (songs[i].id === id) {
      return songs[i];
    }
  }
  return undefined;
}

function noStat(song: Song): PlayStat | undefined {
  return undefined;
}

export default function playerQueriesTest() {
  describe('PlayerQueries', () => {
    it('visible_songs_filters_blocked_and_cloud', 0, () => {
      const songs: Song[] = [
        makeSong('s1', 'Alpha', false),
        makeSong('s2', 'Beta', false),
        makeSong('s3', 'Cloud', true),
        makeSong('s4', 'Blocked', false)
      ];
      expect(idsOf(deriveVisibleSongs(songs, ['s4'], false))).assertDeepEquals(['s1', 's2', 's3']);
      expect(idsOf(deriveVisibleSongs(songs, ['s4'], true))).assertDeepEquals(['s1', 's2']);
    });

    it('queue_songs_handles_cleared_empty_and_filters', 0, () => {
      const songs: Song[] = [
        makeSong('s1', 'Alpha', false),
        makeSong('s2', 'Beta', false),
        makeSong('s3', 'Cloud', true)
      ];
      const visible: Song[] = deriveVisibleSongs(songs, [], false);
      const blocked: Set<string> = new Set<string>(['s1']);
      expect(deriveQueueSongs([], true, visible,
        (id: string): Song | undefined => songById(songs, id), blocked, false).length).assertEqual(0);
      expect(idsOf(deriveQueueSongs([], false, visible,
        (id: string): Song | undefined => songById(songs, id), blocked, false)))
        .assertDeepEquals(['s1', 's2', 's3']);
      expect(idsOf(deriveQueueSongs(['s2', 's1', 'missing', 's3'], false, visible,
        (id: string): Song | undefined => songById(songs, id), blocked, false)))
        .assertDeepEquals(['s2', 's3']);
      expect(idsOf(deriveQueueSongs(['s2', 's3'], false, visible,
        (id: string): Song | undefined => songById(songs, id), new Set<string>(), true)))
        .assertDeepEquals(['s2']);
    });

    it('playlist_songs_filters_blocked_and_cloud', 0, () => {
      const songs: Song[] = [
        makeSong('s1', 'Alpha', false),
        makeSong('s2', 'Beta', false),
        makeSong('s3', 'Cloud', true)
      ];
      const result: Song[] = derivePlaylistSongs(['s2', 's1', 's3'],
        (id: string): Song | undefined => songById(songs, id),
        (id: string): boolean => id === 's1', true);
      expect(idsOf(result)).assertDeepEquals(['s2']);
    });

    it('sorted_songs_returns_copy_and_respects_direction', 0, () => {
      const songs: Song[] = [
        makeSong('s1', 'Beta', false),
        makeSong('s2', 'Alpha', false),
        makeSong('s3', 'Gamma', false)
      ];
      const ascending: Song[] = deriveSortedSongs(songs, SongSortMode.TITLE, true, noStat);
      expect(idsOf(ascending)).assertDeepEquals(['s2', 's1', 's3']);
      expect(idsOf(songs)).assertDeepEquals(['s1', 's2', 's3']);
      const descending: Song[] = deriveSortedSongs(songs, SongSortMode.TITLE, false, noStat);
      expect(idsOf(descending)).assertDeepEquals(['s3', 's1', 's2']);
    });

    it('nearest_visible_index_skips_hidden_and_falls_back', 0, () => {
      const songs: Song[] = [
        makeSong('s1', 'Alpha', false),
        makeSong('s2', 'Cloud', true),
        makeSong('s3', 'Gamma', false),
        makeSong('s4', 'Blocked', false)
      ];
      expect(nearestVisibleIndex(songs, ['s4'], true, 1)).assertEqual(2);
      expect(nearestVisibleIndex(songs, ['s4'], true, 2)).assertEqual(2);
      expect(nearestVisibleIndex(songs, ['s4'], true, 3)).assertEqual(2);
      expect(nearestVisibleIndex(songs, [], true, 1)).assertEqual(2);
      expect(nearestVisibleIndex(songs, ['s1', 's3', 's4'], true, 0)).assertEqual(-1);
      expect(nearestVisibleIndex([], [], false, 0)).assertEqual(-1);
      expect(nearestVisibleIndex(songs, [], true, 99)).assertEqual(3);
    });
  });
}
