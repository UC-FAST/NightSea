import { describe, expect, it } from '@ohos/hypium';
import { Song } from '../main/ets/model/Song';
import { PlayModeType } from '../main/ets/model/PlayMode';
import { PlaybackQueue } from '../main/ets/viewmodel/PlaybackQueue';
import { LibraryShuffle } from '../main/ets/viewmodel/LibraryShuffle';
import { PlaybackNavigator, PlaybackNavigatorHost } from '../main/ets/viewmodel/controllers/PlaybackNavigator';

class NavigatorState {
  songs: Song[] = [];
  currentIndex: number = 0;
  playMode: PlayModeType = PlayModeType.LIST;
  positionMs: number = 0;
  playedIndex: number = -1;
  seekedMs: number = -1;
  queueSignature: string = '';
  blocklistIds: Set<string> = new Set<string>();
}

function makeSong(id: string, cloudOnly: boolean = false): Song {
  const song: Song = new Song();
  song.id = id;
  song.cloudOnly = cloudOnly;
  return song;
}

function indexOfSong(songs: Song[], id: string): number {
  for (let i = 0; i < songs.length; i++) {
    if (songs[i].id === id) {
      return i;
    }
  }
  return -1;
}

function buildHost(state: NavigatorState): PlaybackNavigatorHost {
  const host: PlaybackNavigatorHost = {
    getSongs: (): Song[] => state.songs,
    getCurrentIndex: (): number => state.currentIndex,
    getPlayMode: (): PlayModeType => state.playMode,
    getPositionMs: (): number => state.positionMs,
    indexOfId: (id: string): number => indexOfSong(state.songs, id),
    getQueueSignature: (): string => state.queueSignature,
    bumpQueueVersion: (): void => {
      state.queueSignature = state.queueSignature + 'x';
    },
    playIndex: (index: number): void => {
      state.playedIndex = index;
      state.currentIndex = index;
    },
    seekTo: (positionMs: number): void => {
      state.seekedMs = positionMs;
    },
    isBlocklisted: (id: string): boolean => state.blocklistIds.has(id)
  };
  return host;
}

function makeQueue(ids: string[]): PlaybackQueue {
  const queue: PlaybackQueue = new PlaybackQueue();
  queue.setIds(ids);
  return queue;
}

export default function playbackNavigatorTest() {
  describe('PlaybackNavigator', () => {
    it('next_uses_queue_order', 0, () => {
      const state: NavigatorState = new NavigatorState();
      state.songs = [makeSong('a'), makeSong('b'), makeSong('c')];
      const queue: PlaybackQueue = makeQueue(['a', 'b', 'c']);
      const navigator: PlaybackNavigator =
        new PlaybackNavigator(buildHost(state), queue, new LibraryShuffle());
      navigator.nextTrack();
      expect(state.playedIndex).assertEqual(1);
      expect(queue.ids.length).assertEqual(3);
    });

    it('skips_blocked_and_cloud_only', 0, () => {
      const state: NavigatorState = new NavigatorState();
      state.songs = [makeSong('a'), makeSong('b', true), makeSong('c')];
      state.blocklistIds.add('a');
      const navigator: PlaybackNavigator =
        new PlaybackNavigator(buildHost(state), new PlaybackQueue(), new LibraryShuffle());
      expect(navigator.nextPlayableIndex(0, 1)).assertEqual(2);
    });

    it('peek_does_not_play_or_change_queue', 0, () => {
      const state: NavigatorState = new NavigatorState();
      state.songs = [makeSong('a'), makeSong('b'), makeSong('c')];
      const queue: PlaybackQueue = makeQueue(['a', 'b', 'c']);
      const navigator: PlaybackNavigator =
        new PlaybackNavigator(buildHost(state), queue, new LibraryShuffle());
      const next: Song | undefined = navigator.peekNextSong();
      expect(next !== undefined).assertTrue();
      expect(next !== undefined ? next.id : '').assertEqual('b');
      expect(state.playedIndex).assertEqual(-1);
      expect(queue.ids.length).assertEqual(3);
    });

    it('previous_restarts_when_position_past_threshold', 0, () => {
      const state: NavigatorState = new NavigatorState();
      state.songs = [makeSong('a'), makeSong('b'), makeSong('c')];
      state.currentIndex = 1;
      state.positionMs = 10001;
      const queue: PlaybackQueue = makeQueue(['a', 'b', 'c']);
      const navigator: PlaybackNavigator =
        new PlaybackNavigator(buildHost(state), queue, new LibraryShuffle());
      navigator.previousOrRestart();
      expect(state.seekedMs).assertEqual(0);
      expect(state.playedIndex).assertEqual(-1);
    });

    it('previous_steps_back_when_position_near_start', 0, () => {
      const state: NavigatorState = new NavigatorState();
      state.songs = [makeSong('a'), makeSong('b'), makeSong('c')];
      state.currentIndex = 1;
      state.positionMs = 1000;
      const queue: PlaybackQueue = makeQueue(['a', 'b', 'c']);
      const navigator: PlaybackNavigator =
        new PlaybackNavigator(buildHost(state), queue, new LibraryShuffle());
      navigator.previousOrRestart();
      expect(state.playedIndex).assertEqual(0);
      expect(state.seekedMs).assertEqual(-1);
    });

    it('starts_non_shuffle_from_first_index', 0, () => {
      const state: NavigatorState = new NavigatorState();
      state.songs = [makeSong('a'), makeSong('b')];
      state.currentIndex = -1;
      state.playMode = PlayModeType.LIST;
      const navigator: PlaybackNavigator =
        new PlaybackNavigator(buildHost(state), new PlaybackQueue(), new LibraryShuffle());
      expect(navigator.firstPlayIndex()).assertEqual(0);
    });

    it('starts_shuffle_from_random_playable_index', 0, () => {
      const state: NavigatorState = new NavigatorState();
      state.songs = [makeSong('a', true), makeSong('b'), makeSong('c')];
      state.currentIndex = -1;
      state.playMode = PlayModeType.SHUFFLE;
      const navigator: PlaybackNavigator =
        new PlaybackNavigator(buildHost(state), new PlaybackQueue(), new LibraryShuffle());
      const index: number = navigator.firstPlayIndex();
      expect(index === 1 || index === 2).assertTrue();
    });

    it('returns_minus_one_when_no_shuffle_start_playable', 0, () => {
      const state: NavigatorState = new NavigatorState();
      state.songs = [makeSong('a', true), makeSong('b')];
      state.blocklistIds.add('b');
      state.currentIndex = -1;
      state.playMode = PlayModeType.SHUFFLE;
      const navigator: PlaybackNavigator =
        new PlaybackNavigator(buildHost(state), new PlaybackQueue(), new LibraryShuffle());
      expect(navigator.firstPlayIndex()).assertEqual(-1);
    });

    it('starts_shuffle_from_queue_when_queue_present', 0, () => {
      const state: NavigatorState = new NavigatorState();
      state.songs = [makeSong('a'), makeSong('b'), makeSong('c')];
      state.currentIndex = -1;
      state.playMode = PlayModeType.SHUFFLE;
      const queue: PlaybackQueue = makeQueue(['b', 'c']);
      state.queueSignature = queue.ids.join('\u0001');
      const navigator: PlaybackNavigator =
        new PlaybackNavigator(buildHost(state), queue, new LibraryShuffle());
      const index: number = navigator.firstPlayIndex();
      expect(index === 1 || index === 2).assertTrue();
    });

    it('peeks_relative_multiple_steps_in_queue_order', 0, () => {
      const state: NavigatorState = new NavigatorState();
      state.songs = [makeSong('a'), makeSong('b'), makeSong('c'), makeSong('d')];
      state.currentIndex = 0;
      state.playMode = PlayModeType.LIST;
      const queue: PlaybackQueue = makeQueue(['a', 'b', 'c', 'd']);
      const navigator: PlaybackNavigator =
        new PlaybackNavigator(buildHost(state), queue, new LibraryShuffle());
      expect(navigator.peekRelativeSong(0)?.id).assertEqual('a');
      expect(navigator.peekRelativeSong(1)?.id).assertEqual('b');
      expect(navigator.peekRelativeSong(2)?.id).assertEqual('c');
      expect(navigator.peekRelativeSong(3)?.id).assertEqual('d');
      expect(navigator.peekRelativeSong(4)?.id).assertEqual('a');
      expect(navigator.peekRelativeSong(-1)?.id).assertEqual('d');
      expect(navigator.peekRelativeSong(-3)?.id).assertEqual('b');
      expect(state.playedIndex).assertEqual(-1);
      expect(state.currentIndex).assertEqual(0);
      expect(queue.ids.length).assertEqual(4);
    });

    it('peeks_relative_skipping_unplayable_songs', 0, () => {
      const state: NavigatorState = new NavigatorState();
      state.songs = [makeSong('a'), makeSong('b'), makeSong('c'), makeSong('d'), makeSong('e')];
      state.currentIndex = 0;
      state.playMode = PlayModeType.LIST;
      state.blocklistIds.add('b');
      state.songs[2].cloudOnly = true;
      const navigator: PlaybackNavigator =
        new PlaybackNavigator(buildHost(state), new PlaybackQueue(), new LibraryShuffle());
      expect(navigator.peekRelativeSong(1)?.id).assertEqual('d');
      expect(navigator.peekRelativeSong(2)?.id).assertEqual('e');
      expect(navigator.peekRelativeSong(3)?.id).assertEqual('a');
      expect(navigator.peekRelativeSong(-1)?.id).assertEqual('e');
      expect(navigator.peekRelativeSong(-2)?.id).assertEqual('d');
      expect(state.playedIndex).assertEqual(-1);
    });

    it('clamps_relative_peek_at_sequence_start', 0, () => {
      const state: NavigatorState = new NavigatorState();
      state.songs = [makeSong('a'), makeSong('b'), makeSong('c')];
      state.currentIndex = 1;
      state.playMode = PlayModeType.SEQUENCE;
      const queue: PlaybackQueue = makeQueue(['a', 'b', 'c']);
      const navigator: PlaybackNavigator =
        new PlaybackNavigator(buildHost(state), queue, new LibraryShuffle());
      expect(navigator.peekRelativeSong(-1)?.id).assertEqual('a');
      expect(navigator.peekRelativeSong(-2)?.id).assertEqual('a');
      expect(navigator.peekRelativeSong(-3)?.id).assertEqual('a');
      expect(navigator.peekRelativeSong(2)?.id).assertEqual('a');
      expect(state.playedIndex).assertEqual(-1);

      const libraryState: NavigatorState = new NavigatorState();
      libraryState.songs = [makeSong('a'), makeSong('b'), makeSong('c')];
      libraryState.currentIndex = 1;
      libraryState.playMode = PlayModeType.SEQUENCE;
      const libraryNavigator: PlaybackNavigator =
        new PlaybackNavigator(buildHost(libraryState), new PlaybackQueue(), new LibraryShuffle());
      expect(libraryNavigator.peekRelativeSong(-1)?.id).assertEqual('a');
      expect(libraryNavigator.peekRelativeSong(-2)?.id).assertEqual('a');
      expect(libraryNavigator.peekRelativeSong(2)?.id).assertEqual('a');
      expect(libraryState.playedIndex).assertEqual(-1);
    });

    it('peeks_relative_through_library_shuffle_without_moving_cursor', 0, () => {
      const state: NavigatorState = new NavigatorState();
      state.songs = [makeSong('a'), makeSong('b'), makeSong('c'), makeSong('d')];
      state.currentIndex = 0;
      state.playMode = PlayModeType.SHUFFLE;
      const navigator: PlaybackNavigator =
        new PlaybackNavigator(buildHost(state), new PlaybackQueue(), new LibraryShuffle());
      const seen: string[] = ['a'];
      for (let step = 1; step <= 4; step++) {
        const song: Song | undefined = navigator.peekRelativeSong(step);
        expect(song !== undefined).assertTrue();
        if (song !== undefined) {
          seen.push(song.id);
        }
      }
      const unique: Set<string> = new Set<string>(seen.slice(0, 4));
      expect(unique.size).assertEqual(4);
      expect(seen[4]).assertEqual('a');
      expect(state.playedIndex).assertEqual(-1);
      expect(state.currentIndex).assertEqual(0);
      const back: Song | undefined = navigator.peekRelativeSong(-1);
      expect(back !== undefined ? back.id : '').assertEqual(seen[3]);
    });

    it('peeks_relative_through_queue_shuffle', 0, () => {
      const state: NavigatorState = new NavigatorState();
      state.songs = [makeSong('a'), makeSong('b'), makeSong('c')];
      state.currentIndex = 0;
      state.playMode = PlayModeType.SHUFFLE;
      const queue: PlaybackQueue = makeQueue(['a', 'b', 'c']);
      const navigator: PlaybackNavigator =
        new PlaybackNavigator(buildHost(state), queue, new LibraryShuffle());
      const first: Song | undefined = navigator.peekRelativeSong(1);
      const second: Song | undefined = navigator.peekRelativeSong(2);
      const third: Song | undefined = navigator.peekRelativeSong(3);
      expect(first !== undefined && first.id !== 'a').assertTrue();
      expect(second !== undefined).assertTrue();
      expect(first !== undefined && second !== undefined && first.id !== second.id).assertTrue();
      expect(third !== undefined ? third.id : '').assertEqual('a');
      expect(queue.ids.length).assertEqual(3);
      expect(state.playedIndex).assertEqual(-1);
    });
  });
}
