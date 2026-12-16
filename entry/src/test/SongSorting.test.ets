import { describe, expect, it } from '@ohos/hypium';
import { Song, SongSortMode } from '../main/ets/model/Song';
import { PlayStat } from '../main/ets/model/PlayStat';
import { compareSongsWith, sortSongsWith } from '../main/ets/common/SongSorting';

function makeSong(id: string, title: string, addedAt: number): Song {
  const song: Song = new Song();
  song.id = id;
  song.title = title;
  song.addedAt = addedAt;
  return song;
}

function makeStat(count: number, lastPlayedAt: number): PlayStat {
  const stat: PlayStat = new PlayStat();
  stat.count = count;
  stat.lastPlayedAt = lastPlayedAt;
  return stat;
}

const NO_STATS: Map<string, PlayStat> = new Map<string, PlayStat>();

function statLookup(song: Song): PlayStat | undefined {
  return NO_STATS.get(song.id);
}

export default function songSortingTest() {
  describe('SongSorting', () => {
    it('sorts_by_title_both_directions', 0, () => {
      const songs: Song[] = [makeSong('c', 'C', 3), makeSong('a', 'A', 1), makeSong('b', 'B', 2)];
      const asc: Song[] = sortSongsWith(songs, SongSortMode.TITLE, true, statLookup);
      expect(asc[0].id).assertEqual('a');
      expect(asc[2].id).assertEqual('c');
      const desc: Song[] = sortSongsWith(songs, SongSortMode.TITLE, false, statLookup);
      expect(desc[0].id).assertEqual('c');
      expect(desc[2].id).assertEqual('a');
    });

    it('sorts_by_added_at', 0, () => {
      const songs: Song[] = [makeSong('c', 'C', 40), makeSong('a', 'A', 20), makeSong('b', 'B', 30)];
      const asc: Song[] = sortSongsWith(songs, SongSortMode.ADDED_AT, true, statLookup);
      expect(asc[0].id).assertEqual('a');
      expect(asc[1].id).assertEqual('b');
      expect(asc[2].id).assertEqual('c');
    });

    it('sorts_by_recent_play', 0, () => {
      const songs: Song[] = [makeSong('a', 'A', 1), makeSong('b', 'B', 2)];
      NO_STATS.set('a', makeStat(1, 100));
      NO_STATS.set('b', makeStat(1, 200));
      const asc: Song[] = sortSongsWith(songs, SongSortMode.RECENT, true, statLookup);
      expect(asc[0].id).assertEqual('a');
      NO_STATS.clear();
    });

    it('sorts_by_play_count', 0, () => {
      const songs: Song[] = [makeSong('a', 'A', 1), makeSong('b', 'B', 2)];
      NO_STATS.set('a', makeStat(5, 100));
      NO_STATS.set('b', makeStat(1, 200));
      const desc: Song[] = sortSongsWith(songs, SongSortMode.PLAY_COUNT, false, statLookup);
      expect(desc[0].id).assertEqual('a');
      NO_STATS.clear();
    });

    it('sorts_by_track_number_with_unknown_last', 0, () => {
      const track1: Song = makeSong('b', 'B', 2);
      track1.trackNo = 1;
      const track2: Song = makeSong('c', 'C', 3);
      track2.trackNo = 2;
      const track3: Song = makeSong('a', 'A', 1);
      track3.trackNo = 3;
      const unknown: Song = makeSong('d', 'D', 4);
      const songs: Song[] = [track3, unknown, track1, track2];

      const asc: Song[] = sortSongsWith(songs, SongSortMode.TRACK_NO, true, statLookup);
      expect(asc[0].id).assertEqual('b');
      expect(asc[1].id).assertEqual('c');
      expect(asc[2].id).assertEqual('a');
      expect(asc[3].id).assertEqual('d');

      const desc: Song[] = sortSongsWith(songs, SongSortMode.TRACK_NO, false, statLookup);
      expect(desc[0].id).assertEqual('a');
      expect(desc[1].id).assertEqual('c');
      expect(desc[2].id).assertEqual('b');
      expect(desc[3].id).assertEqual('d');
    });

    it('breaks_ties_by_added_at_then_id', 0, () => {
      const a: Song = makeSong('b', 'Same', 10);
      const b: Song = makeSong('a', 'Same', 10);
      const c: Song = makeSong('c', 'Same', 5);
      const sorted: Song[] = sortSongsWith([a, b, c], SongSortMode.TITLE, true, statLookup);
      expect(sorted[0].id).assertEqual('c');
      expect(sorted[1].id).assertEqual('a');
      expect(sorted[2].id).assertEqual('b');
      expect(compareSongsWith(a, b, SongSortMode.TITLE, true, statLookup) > 0).assertTrue();
    });

    it('does_not_mutate_input', 0, () => {
      const songs: Song[] = [makeSong('b', 'B', 2), makeSong('a', 'A', 1)];
      sortSongsWith(songs, SongSortMode.TITLE, true, statLookup);
      expect(songs[0].id).assertEqual('b');
    });

    it('prefetches_each_stat_once_for_stat_sorts', 0, () => {
      const songs: Song[] = [];
      for (let i = 0; i < 6; i++) {
        const song: Song = makeSong(`s${i}`, `Title ${i}`, i + 1);
        songs.push(song);
      }
      let calls: number = 0;
      const stats: Map<string, PlayStat> = new Map<string, PlayStat>();
      stats.set('s0', makeStat(2, 500));
      stats.set('s3', makeStat(9, 100));
      const lookup = (song: Song): PlayStat | undefined => {
        calls++;
        return stats.get(song.id);
      };
      const byRecent: Song[] = sortSongsWith(songs, SongSortMode.RECENT, false, lookup);
      expect(calls).assertEqual(songs.length);
      expect(byRecent[0].id).assertEqual('s0');
      expect(byRecent[1].id).assertEqual('s3');
      calls = 0;
      const byCount: Song[] = sortSongsWith(songs, SongSortMode.PLAY_COUNT, false, lookup);
      expect(calls).assertEqual(songs.length);
      expect(byCount[0].id).assertEqual('s3');
    });
  });
}
