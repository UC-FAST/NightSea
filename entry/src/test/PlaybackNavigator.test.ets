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
  });
}
