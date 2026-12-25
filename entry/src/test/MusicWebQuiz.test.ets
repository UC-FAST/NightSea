import { describe, expect, it } from '@ohos/hypium';
import {
  generateWebQuiz,
  generateWebQuizForKind,
  isWebQuizMulti,
  WebQuizDraft,
  webQuizKindKey,
  WebQuizKind,
  WebQuizSong
} from '../main/ets/service/musicweb/MusicWebQuiz';

const DAY_MS: number = 24 * 60 * 60 * 1000;
const HOUR_MS: number = 60 * 60 * 1000;
const NOW: number = 1700000000000;

function at(daysAgo: number): number {
  return NOW - daysAgo * DAY_MS;
}

function song(id: string, title: string, artist: string, fav: boolean, playCount: number,
  lastPlayedAt: number): WebQuizSong {
  const item: WebQuizSong = {
    id: id,
    title: title,
    artist: artist,
    fav: fav,
    playCount: playCount,
    lastPlayedAt: lastPlayedAt
  };
  return item;
}

function fixedRng(value: number): () => number {
  return (): number => value;
}

function labelsOf(draft: WebQuizDraft, correct: boolean): string[] {
  const out: string[] = [];
  for (let i = 0; i < draft.options.length; i++) {
    if (draft.options[i].correct === correct) {
      out.push(draft.options[i].label);
    }
  }
  return out;
}

function sortedCopy(values: string[]): string[] {
  const copy: string[] = values.slice();
  copy.sort();
  return copy;
}

function joinSorted(values: string[]): string {
  return sortedCopy(values).join(',');
}

function hasLabel(draft: WebQuizDraft, label: string): boolean {
  for (let i = 0; i < draft.options.length; i++) {
    if (draft.options[i].label === label) {
      return true;
    }
  }
  return false;
}

function expectValidOptionIds(draft: WebQuizDraft): void {
  const allowed: string = 'abcdef';
  const seen: Set<string> = new Set<string>();
  for (let i = 0; i < draft.options.length; i++) {
    const id: string = draft.options[i].id;
    expect(id.length).assertEqual(1);
    expect(allowed.indexOf(id) >= 0).assertTrue();
    expect(seen.has(id)).assertFalse();
    seen.add(id);
  }
  expect(draft.options.length <= 6).assertTrue();
}

export default function musicWebQuizTest() {
  describe('music_web_quiz', () => {
    it('maps_kind_keys_and_multi_flags', 0, () => {
      expect(webQuizKindKey(WebQuizKind.RECENT_FREQUENT)).assertEqual('recent_frequent');
      expect(webQuizKindKey(WebQuizKind.RECENT_PLAYED)).assertEqual('recent_played');
      expect(webQuizKindKey(WebQuizKind.NEVER_PLAYED)).assertEqual('never_played');
      expect(webQuizKindKey(WebQuizKind.FAVORITE_PICK)).assertEqual('favorite_pick');
      expect(webQuizKindKey(WebQuizKind.FAVORITE_RECENT)).assertEqual('favorite_recent');
      expect(webQuizKindKey(WebQuizKind.LONG_UNPLAYED)).assertEqual('long_unplayed');
      expect(webQuizKindKey(WebQuizKind.FREQUENT_PICK)).assertEqual('frequent_pick');
      expect(webQuizKindKey(WebQuizKind.LATEST_PLAYED)).assertEqual('latest_played');
      expect(isWebQuizMulti(WebQuizKind.RECENT_FREQUENT)).assertTrue();
      expect(isWebQuizMulti(WebQuizKind.RECENT_PLAYED)).assertTrue();
      expect(isWebQuizMulti(WebQuizKind.NEVER_PLAYED)).assertTrue();
      expect(isWebQuizMulti(WebQuizKind.FAVORITE_PICK)).assertTrue();
      expect(isWebQuizMulti(WebQuizKind.FAVORITE_RECENT)).assertTrue();
      expect(isWebQuizMulti(WebQuizKind.LONG_UNPLAYED)).assertTrue();
      expect(isWebQuizMulti(WebQuizKind.FREQUENT_PICK)).assertFalse();
      expect(isWebQuizMulti(WebQuizKind.LATEST_PLAYED)).assertFalse();
      const empty: WebQuizSong[] = [];
      expect(generateWebQuiz(empty, NOW, fixedRng(0.37)) === undefined).assertTrue();
      expect(generateWebQuiz(empty, NaN, fixedRng(0.37)) === undefined).assertTrue();
      expect(generateWebQuizForKind(WebQuizKind.FAVORITE_PICK, empty, NaN, fixedRng(0.37)) === undefined).assertTrue();
    });

    it('recent_frequent_uses_top_two_recent_and_stale_or_never_distractors', 0, () => {
      const songs: WebQuizSong[] = [
        song('a', 'A', 'ArtistA', false, 5, at(1)),
        song('b', 'B', 'ArtistB', false, 3, at(2)),
        song('c', 'C', 'ArtistC', false, 2, at(3)),
        song('d', 'D', 'ArtistD', false, 0, 0),
        song('e', 'E', 'ArtistE', false, 1, at(120)),
        song('f', 'F', 'ArtistF', false, 2, at(100)),
        song('g', 'G', 'ArtistG', false, 0, at(5)),
        song('h', 'H', 'ArtistH', false, 5, at(200))
      ];
      const draft: WebQuizDraft | undefined =
        generateWebQuizForKind(WebQuizKind.RECENT_FREQUENT, songs, NOW, fixedRng(0.37));
      expect(draft !== undefined).assertTrue();
      if (draft === undefined) {
        return;
      }
      expect(draft.kind).assertEqual(WebQuizKind.RECENT_FREQUENT);
      expect(draft.multi).assertTrue();
      expect(draft.options.length).assertEqual(4);
      expect(joinSorted(labelsOf(draft, true))).assertEqual('A,B');
      const wrong: string = joinSorted(labelsOf(draft, false));
      expect(wrong === 'D,E' || wrong === 'D,F' || wrong === 'E,F').assertTrue();
      expect(hasLabel(draft, 'C')).assertFalse();
      expect(hasLabel(draft, 'G')).assertFalse();
      expect(hasLabel(draft, 'H')).assertFalse();
      expectValidOptionIds(draft);
      const noDistractor: WebQuizSong[] = [songs[0], songs[1], songs[2]];
      expect(generateWebQuizForKind(WebQuizKind.RECENT_FREQUENT, noDistractor, NOW, fixedRng(0.37)) === undefined)
        .assertTrue();
    });

    it('recent_played_groups_by_14_day_and_60_day_windows', 0, () => {
      const songs: WebQuizSong[] = [
        song('r1', 'R1', 'A', false, 1, at(2)),
        song('r2', 'R2', 'A', false, 0, at(10)),
        song('r3', 'R3', 'A', false, 5, NOW - 14 * DAY_MS),
        song('s1', 'S1', 'B', false, 0, 0),
        song('s2', 'S2', 'B', false, 3, at(61)),
        song('s3', 'S3', 'B', false, 4, at(100)),
        song('m1', 'M1', 'C', false, 2, at(20))
      ];
      const draft: WebQuizDraft | undefined =
        generateWebQuizForKind(WebQuizKind.RECENT_PLAYED, songs, NOW, fixedRng(0.37));
      expect(draft !== undefined).assertTrue();
      if (draft === undefined) {
        return;
      }
      expect(draft.kind).assertEqual(WebQuizKind.RECENT_PLAYED);
      expect(draft.options.length).assertEqual(4);
      const correct: string = joinSorted(labelsOf(draft, true));
      expect(correct.indexOf('M1') < 0).assertTrue();
      expect(correct === 'R1,R2' || correct === 'R1,R3' || correct === 'R2,R3').assertTrue();
      const wrong: string = joinSorted(labelsOf(draft, false));
      expect(wrong === 'S1,S2' || wrong === 'S1,S3' || wrong === 'S2,S3').assertTrue();
      expect(hasLabel(draft, 'M1')).assertFalse();
      expectValidOptionIds(draft);
      const bigger: WebQuizDraft | undefined =
        generateWebQuizForKind(WebQuizKind.RECENT_PLAYED, songs, NOW, fixedRng(0.9));
      expect(bigger !== undefined).assertTrue();
      if (bigger !== undefined) {
        expect(labelsOf(bigger, true).length).assertEqual(3);
        expect(labelsOf(bigger, false).length).assertEqual(3);
        expect(bigger.options.length).assertEqual(6);
        expectValidOptionIds(bigger);
      }
      const oneRecent: WebQuizSong[] = [songs[0], songs[3], songs[4]];
      expect(generateWebQuizForKind(WebQuizKind.RECENT_PLAYED, oneRecent, NOW, fixedRng(0.37)) === undefined)
        .assertTrue();
    });

    it('never_played_pairs_with_frequent_songs', 0, () => {
      const songs: WebQuizSong[] = [
        song('n1', 'N1', 'A', false, 0, 0),
        song('n2', 'N2', 'A', false, 0, 0),
        song('f1', 'F1', 'B', false, 3, at(1)),
        song('f2', 'F2', 'B', false, 5, at(25)),
        song('p1', 'P1', 'C', false, 3, at(40)),
        song('p2', 'P2', 'C', false, 2, at(1)),
        song('p3', 'P3', 'C', false, 0, at(5))
      ];
      const draft: WebQuizDraft | undefined =
        generateWebQuizForKind(WebQuizKind.NEVER_PLAYED, songs, NOW, fixedRng(0.37));
      expect(draft !== undefined).assertTrue();
      if (draft === undefined) {
        return;
      }
      expect(draft.kind).assertEqual(WebQuizKind.NEVER_PLAYED);
      expect(joinSorted(labelsOf(draft, true))).assertEqual('N1,N2');
      expect(joinSorted(labelsOf(draft, false))).assertEqual('F1,F2');
      expect(hasLabel(draft, 'P1')).assertFalse();
      expect(hasLabel(draft, 'P2')).assertFalse();
      expect(hasLabel(draft, 'P3')).assertFalse();
      expectValidOptionIds(draft);
      const poorFrequent: WebQuizSong[] = [songs[0], songs[1], songs[2], songs[4]];
      expect(generateWebQuizForKind(WebQuizKind.NEVER_PLAYED, poorFrequent, NOW, fixedRng(0.37)) === undefined)
        .assertTrue();
    });

    it('favorite_pick_groups_favorites_and_non_favorites', 0, () => {
      const songs: WebQuizSong[] = [
        song('f1', 'F1', 'A', true, 0, 0),
        song('f2', 'F2', 'B', true, 1, at(3)),
        song('n1', 'N1', 'C', false, 0, 0),
        song('n2', 'N2', 'D', false, 2, at(4))
      ];
      const draft: WebQuizDraft | undefined =
        generateWebQuizForKind(WebQuizKind.FAVORITE_PICK, songs, NOW, fixedRng(0.37));
      expect(draft !== undefined).assertTrue();
      if (draft === undefined) {
        return;
      }
      expect(draft.kind).assertEqual(WebQuizKind.FAVORITE_PICK);
      expect(draft.multi).assertTrue();
      expect(joinSorted(labelsOf(draft, true))).assertEqual('F1,F2');
      expect(joinSorted(labelsOf(draft, false))).assertEqual('N1,N2');
      expect(draft.options.length).assertEqual(4);
      expectValidOptionIds(draft);
      const oneFav: WebQuizSong[] = [songs[0], songs[2], songs[3]];
      expect(generateWebQuizForKind(WebQuizKind.FAVORITE_PICK, oneFav, NOW, fixedRng(0.37)) === undefined)
        .assertTrue();
    });

    it('favorite_recent_requires_favorite_and_recent_play', 0, () => {
      const songs: WebQuizSong[] = [
        song('fr1', 'FR1', 'A', true, 1, at(5)),
        song('fr2', 'FR2', 'B', true, 0, at(20)),
        song('wn1', 'WN1', 'C', false, 0, 0),
        song('wn2', 'WN2', 'D', false, 4, at(100)),
        song('x1', 'X1', 'E', true, 0, 0),
        song('x2', 'X2', 'E', true, 6, at(100)),
        song('x3', 'X3', 'E', false, 6, at(5)),
        song('x4', 'X4', 'E', false, 2, at(20))
      ];
      const draft: WebQuizDraft | undefined =
        generateWebQuizForKind(WebQuizKind.FAVORITE_RECENT, songs, NOW, fixedRng(0.37));
      expect(draft !== undefined).assertTrue();
      if (draft === undefined) {
        return;
      }
      expect(draft.kind).assertEqual(WebQuizKind.FAVORITE_RECENT);
      expect(joinSorted(labelsOf(draft, true))).assertEqual('FR1,FR2');
      expect(joinSorted(labelsOf(draft, false))).assertEqual('WN1,WN2');
      expect(hasLabel(draft, 'X1')).assertFalse();
      expect(hasLabel(draft, 'X2')).assertFalse();
      expect(hasLabel(draft, 'X3')).assertFalse();
      expect(hasLabel(draft, 'X4')).assertFalse();
      expectValidOptionIds(draft);
      const oneCorrect: WebQuizSong[] = [songs[0], songs[2], songs[3]];
      expect(generateWebQuizForKind(WebQuizKind.FAVORITE_RECENT, oneCorrect, NOW, fixedRng(0.37)) === undefined)
        .assertTrue();
    });

    it('long_unplayed_pairs_old_plays_with_current_rotation', 0, () => {
      const songs: WebQuizSong[] = [
        song('o1', 'O1', 'A', false, 2, at(200)),
        song('o2', 'O2', 'A', false, 1, at(181)),
        song('r1', 'R1', 'B', false, 2, at(5)),
        song('r2', 'R2', 'B', false, 4, at(13)),
        song('x1', 'X1', 'C', false, 1, at(100)),
        song('x2', 'X2', 'C', false, 0, 0),
        song('x3', 'X3', 'C', false, 1, at(2)),
        song('x4', 'X4', 'C', false, 0, at(200)),
        song('x5', 'X5', 'C', false, 3, at(180))
      ];
      const draft: WebQuizDraft | undefined =
        generateWebQuizForKind(WebQuizKind.LONG_UNPLAYED, songs, NOW, fixedRng(0.37));
      expect(draft !== undefined).assertTrue();
      if (draft === undefined) {
        return;
      }
      expect(draft.kind).assertEqual(WebQuizKind.LONG_UNPLAYED);
      expect(joinSorted(labelsOf(draft, true))).assertEqual('O1,O2');
      expect(joinSorted(labelsOf(draft, false))).assertEqual('R1,R2');
      expect(hasLabel(draft, 'X1')).assertFalse();
      expect(hasLabel(draft, 'X2')).assertFalse();
      expect(hasLabel(draft, 'X3')).assertFalse();
      expect(hasLabel(draft, 'X4')).assertFalse();
      expect(hasLabel(draft, 'X5')).assertFalse();
      expectValidOptionIds(draft);
      const oneRecent: WebQuizSong[] = [songs[0], songs[1], songs[2]];
      expect(generateWebQuizForKind(WebQuizKind.LONG_UNPLAYED, oneRecent, NOW, fixedRng(0.37)) === undefined)
        .assertTrue();
    });

    it('frequent_pick_single_uses_frequent_song_and_rare_distractors', 0, () => {
      const songs: WebQuizSong[] = [
        song('c1', 'C1', 'A', false, 3, at(10)),
        song('c2', 'C2', 'A', false, 5, at(29)),
        song('w1', 'W1', 'B', false, 0, 0),
        song('w2', 'W2', 'B', false, 1, at(100)),
        song('w3', 'W3', 'B', false, 1, 0),
        song('x1', 'X1', 'C', false, 2, at(10)),
        song('x2', 'X2', 'C', false, 3, at(40)),
        song('x3', 'X3', 'C', false, 1, at(50))
      ];
      const draft: WebQuizDraft | undefined =
        generateWebQuizForKind(WebQuizKind.FREQUENT_PICK, songs, NOW, fixedRng(0.37));
      expect(draft !== undefined).assertTrue();
      if (draft === undefined) {
        return;
      }
      expect(draft.kind).assertEqual(WebQuizKind.FREQUENT_PICK);
      expect(draft.multi).assertFalse();
      expect(draft.options.length).assertEqual(4);
      expect(labelsOf(draft, true).length).assertEqual(1);
      const correct: string = labelsOf(draft, true)[0];
      expect(correct === 'C1' || correct === 'C2').assertTrue();
      expect(joinSorted(labelsOf(draft, false))).assertEqual('W1,W2,W3');
      expect(hasLabel(draft, 'X1')).assertFalse();
      expect(hasLabel(draft, 'X2')).assertFalse();
      expect(hasLabel(draft, 'X3')).assertFalse();
      expectValidOptionIds(draft);
      const fewRare: WebQuizSong[] = [songs[0], songs[2], songs[3]];
      expect(generateWebQuizForKind(WebQuizKind.FREQUENT_PICK, fewRare, NOW, fixedRng(0.37)) === undefined)
        .assertTrue();
      const noFrequent: WebQuizSong[] = [songs[2], songs[3], songs[4], songs[5]];
      expect(generateWebQuizForKind(WebQuizKind.FREQUENT_PICK, noFrequent, NOW, fixedRng(0.37)) === undefined)
        .assertTrue();
    });

    it('latest_played_requires_unique_max_and_24h_margin', 0, () => {
      const maxAt: number = NOW - 3 * HOUR_MS;
      const songs: WebQuizSong[] = [
        song('a', 'A', 'A', false, 1, maxAt),
        song('b', 'B', 'B', false, 1, maxAt - 24 * HOUR_MS),
        song('c', 'C', 'C', false, 0, 0),
        song('d', 'D', 'D', false, 2, NOW - 50 * HOUR_MS),
        song('e', 'E', 'E', false, 3, NOW - 20 * HOUR_MS)
      ];
      const draft: WebQuizDraft | undefined =
        generateWebQuizForKind(WebQuizKind.LATEST_PLAYED, songs, NOW, fixedRng(0.37));
      expect(draft !== undefined).assertTrue();
      if (draft === undefined) {
        return;
      }
      expect(draft.kind).assertEqual(WebQuizKind.LATEST_PLAYED);
      expect(draft.multi).assertFalse();
      expect(draft.options.length).assertEqual(4);
      expect(joinSorted(labelsOf(draft, true))).assertEqual('A');
      expect(joinSorted(labelsOf(draft, false))).assertEqual('B,C,D');
      expect(hasLabel(draft, 'E')).assertFalse();
      expectValidOptionIds(draft);

      const tied: WebQuizSong[] = [
        song('a1', 'A1', 'A', false, 1, maxAt),
        song('a2', 'A2', 'A', false, 1, maxAt),
        song('b', 'B', 'B', false, 1, maxAt - 30 * HOUR_MS),
        song('c', 'C', 'C', false, 0, 0),
        song('d', 'D', 'D', false, 1, NOW - 60 * HOUR_MS)
      ];
      expect(generateWebQuizForKind(WebQuizKind.LATEST_PLAYED, tied, NOW, fixedRng(0.37)) === undefined)
        .assertTrue();
      const tooFew: WebQuizSong[] = [songs[0], songs[1], songs[4]];
      expect(generateWebQuizForKind(WebQuizKind.LATEST_PLAYED, tooFew, NOW, fixedRng(0.37)) === undefined)
        .assertTrue();
      const neverAll: WebQuizSong[] = [song('n1', 'N1', 'A', false, 0, 0), song('n2', 'N2', 'B', false, 0, 0)];
      expect(generateWebQuizForKind(WebQuizKind.LATEST_PLAYED, neverAll, NOW, fixedRng(0.37)) === undefined)
        .assertTrue();
    });

    it('random_question_picks_an_eligible_kind_or_returns_undefined', 0, () => {
      const songs: WebQuizSong[] = [
        song('f1', 'F1', 'A', true, 0, 0),
        song('f2', 'F2', 'B', true, 1, at(3)),
        song('n1', 'N1', 'C', false, 0, 0),
        song('n2', 'N2', 'D', false, 2, at(4))
      ];
      const draft: WebQuizDraft | undefined = generateWebQuiz(songs, NOW, fixedRng(0.37));
      expect(draft !== undefined).assertTrue();
      if (draft === undefined) {
        return;
      }
      expect(isWebQuizMulti(draft.kind)).assertEqual(isWebQuizMulti(draft.kind));
      expectValidOptionIds(draft);
      const tiny: WebQuizSong[] = [song('only', 'Only', 'A', false, 0, 0)];
      expect(generateWebQuiz(tiny, NOW, fixedRng(0.37)) === undefined).assertTrue();
    });
  });
}
