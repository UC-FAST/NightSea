import { describe, expect, it } from '@ohos/hypium';
import { PlayModeType } from '../main/ets/model/PlayMode';
import { Song } from '../main/ets/model/Song';
import { isSelfSignedTlsConnection, NasConnection } from '../main/ets/model/NasConnection';
import { NasPlaybackQueue } from '../main/ets/viewmodel/NasPlaybackQueue';
import { NasClient } from '../main/ets/service/nas/NasClient';
import { NasStreamSource } from '../main/ets/service/nas/NasStreamSource';

function makeSong(id: string): Song {
  const song: Song = new Song();
  song.id = id;
  song.title = id;
  song.remoteOnly = true;
  song.remoteConnectionId = 'nas-1';
  song.sourcePath = `/${id}.mp3`;
  return song;
}

function makeConnection(): NasConnection {
  const connection: NasConnection = new NasConnection();
  connection.id = 'nas-1';
  connection.name = 'Home NAS';
  connection.host = '192.168.1.10';
  connection.port = 80;
  connection.rootPath = '/dav';
  connection.username = 'listener';
  connection.useTls = false;
  return connection;
}

export default function nasPlaybackTest() {
  describe('nas_playback', () => {
    it('builds_stream_url_and_basic_auth_header', 0, () => {
      const client: NasClient = new NasClient(makeConnection(), 'secret');
      const source: NasStreamSource = client.streamSource('/Music/a.mp3');
      expect(source.url).assertEqual('http://192.168.1.10/dav/Music/a.mp3');
      expect(source.headers.Authorization.startsWith('Basic ')).assertTrue();
      expect(source.allowSelfSigned).assertFalse();
    });

    it('detects_self_signed_tls_connection', 0, () => {
      const secure: NasConnection = makeConnection();
      secure.useTls = true;
      secure.allowSelfSigned = true;
      expect(isSelfSignedTlsConnection(secure)).assertTrue();
      secure.allowSelfSigned = false;
      expect(isSelfSignedTlsConnection(secure)).assertFalse();

      const plain: NasConnection = makeConnection();
      plain.allowSelfSigned = true;
      expect(isSelfSignedTlsConnection(plain)).assertFalse();
    });

    it('marks_self_signed_https_stream', 0, () => {
      const connection: NasConnection = makeConnection();
      connection.useTls = true;
      connection.allowSelfSigned = true;
      const client: NasClient = new NasClient(connection, 'secret');
      const source: NasStreamSource = client.streamSource('/Music/a.mp3');
      expect(source.url.startsWith('https://')).assertTrue();
      expect(source.allowSelfSigned).assertTrue();
    });

    it('walks_online_queue_in_list_mode', 0, () => {
      const queue: NasPlaybackQueue = new NasPlaybackQueue();
      expect(queue.setSongs([makeSong('a'), makeSong('b'), makeSong('c')], 'b')).assertTrue();
      expect(queue.current()?.id).assertEqual('b');
      expect(queue.previous(PlayModeType.LIST)?.id).assertEqual('a');
      expect(queue.next(PlayModeType.LIST)?.id).assertEqual('b');
      expect(queue.next(PlayModeType.LIST)?.id).assertEqual('c');
      expect(queue.next(PlayModeType.LIST)?.id).assertEqual('a');
      expect(queue.next(PlayModeType.LIST)?.id).assertEqual('b');
      expect(queue.previous(PlayModeType.LIST)?.id).assertEqual('a');
      expect(queue.previous(PlayModeType.LIST)?.id).assertEqual('c');
    });

    it('stops_online_queue_at_edges_in_sequence_mode', 0, () => {
      const queue: NasPlaybackQueue = new NasPlaybackQueue();
      expect(queue.setSongs([makeSong('a'), makeSong('b'), makeSong('c')], 'a')).assertTrue();
      expect(queue.previous(PlayModeType.SEQUENCE) === undefined).assertTrue();
      expect(queue.next(PlayModeType.SEQUENCE)?.id).assertEqual('b');
      expect(queue.next(PlayModeType.SEQUENCE)?.id).assertEqual('c');
      expect(queue.next(PlayModeType.SEQUENCE) === undefined).assertTrue();
      expect(queue.previous(PlayModeType.SEQUENCE)?.id).assertEqual('b');
    });

    it('previews_online_queue_edges_by_mode', 0, () => {
      const queue: NasPlaybackQueue = new NasPlaybackQueue();
      expect(queue.setSongs([makeSong('a'), makeSong('b'), makeSong('c')], 'a')).assertTrue();
      expect(queue.peek(-1, PlayModeType.LIST)?.id).assertEqual('c');
      expect(queue.peek(-1, PlayModeType.SEQUENCE) === undefined).assertTrue();
      expect(queue.peek(1, PlayModeType.SEQUENCE)?.id).assertEqual('b');
      expect(queue.setIndex(2)?.id).assertEqual('c');
      expect(queue.peek(1, PlayModeType.LIST)?.id).assertEqual('a');
      expect(queue.peek(1, PlayModeType.SEQUENCE) === undefined).assertTrue();
      expect(queue.peek(-1, PlayModeType.LIST)?.id).assertEqual('b');
    });

    it('previews_multi_step_online_queue_offsets', 0, () => {
      const queue: NasPlaybackQueue = new NasPlaybackQueue();
      expect(queue.setSongs([makeSong('a'), makeSong('b'), makeSong('c')], 'b')).assertTrue();
      expect(queue.peekOffset(0, PlayModeType.LIST)?.id).assertEqual('b');
      expect(queue.peekOffset(2, PlayModeType.LIST)?.id).assertEqual('a');
      expect(queue.peekOffset(4, PlayModeType.LIST)?.id).assertEqual('c');
      expect(queue.peekOffset(-2, PlayModeType.LIST)?.id).assertEqual('c');
      expect(queue.peekOffset(1, PlayModeType.SEQUENCE)?.id).assertEqual('c');
      expect(queue.peekOffset(2, PlayModeType.SEQUENCE) === undefined).assertTrue();
      expect(queue.peekOffset(-1, PlayModeType.SEQUENCE)?.id).assertEqual('a');
      expect(queue.peekOffset(-2, PlayModeType.SEQUENCE) === undefined).assertTrue();
      expect(queue.current()?.id).assertEqual('b');

      const shuffle: NasPlaybackQueue = new NasPlaybackQueue();
      expect(shuffle.setSongs([makeSong('a'), makeSong('b'), makeSong('c')], 'b')).assertTrue();
      const one: Song | undefined = shuffle.peekOffset(1, PlayModeType.SHUFFLE);
      const two: Song | undefined = shuffle.peekOffset(2, PlayModeType.SHUFFLE);
      const three: Song | undefined = shuffle.peekOffset(3, PlayModeType.SHUFFLE);
      expect(one !== undefined && one.id !== 'b').assertTrue();
      expect(two !== undefined && two.id !== 'b').assertTrue();
      expect(one !== undefined && two !== undefined && one.id !== two.id).assertTrue();
      expect(three !== undefined ? three.id : '').assertEqual('b');
      expect(shuffle.current()?.id).assertEqual('b');
    });

    it('wraps_after_removing_last_song_in_list_mode', 0, () => {
      const listQueue: NasPlaybackQueue = new NasPlaybackQueue();
      expect(listQueue.setSongs([makeSong('a'), makeSong('b')], 'b')).assertTrue();
      expect(listQueue.remove('b')).assertTrue();
      expect(listQueue.current()?.id).assertEqual('b');
      expect(listQueue.next(PlayModeType.LIST)?.id).assertEqual('a');

      const sequenceQueue: NasPlaybackQueue = new NasPlaybackQueue();
      expect(sequenceQueue.setSongs([makeSong('a'), makeSong('b')], 'b')).assertTrue();
      expect(sequenceQueue.remove('b')).assertTrue();
      expect(sequenceQueue.next(PlayModeType.SEQUENCE) === undefined).assertTrue();
    });

    it('repeats_current_song_in_single_mode', 0, () => {
      const queue: NasPlaybackQueue = new NasPlaybackQueue();
      queue.setSongs([makeSong('a'), makeSong('b')], 'b');
      expect(queue.next(PlayModeType.SINGLE)?.id).assertEqual('b');
      expect(queue.previous(PlayModeType.SINGLE)?.id).assertEqual('b');
    });

    it('clears_online_queue_and_stops_navigation', 0, () => {
      const queue: NasPlaybackQueue = new NasPlaybackQueue();
      queue.setSongs([makeSong('a'), makeSong('b')], 'b');
      queue.clear();
      expect(queue.count()).assertEqual(0);
      expect(queue.current() === undefined).assertTrue();
      expect(queue.next(PlayModeType.LIST) === undefined).assertTrue();
      expect(queue.previous(PlayModeType.LIST) === undefined).assertTrue();
    });

    it('removes_non_current_song_and_keeps_navigation', 0, () => {
      const queue: NasPlaybackQueue = new NasPlaybackQueue();
      queue.setSongs([makeSong('a'), makeSong('b'), makeSong('c')], 'b');
      expect(queue.remove('a')).assertTrue();
      expect(queue.count()).assertEqual(2);
      expect(queue.current()?.id).assertEqual('b');
      expect(queue.next(PlayModeType.LIST)?.id).assertEqual('c');
      expect(queue.remove('missing')).assertFalse();
    });

    it('removes_current_song_but_keeps_playing', 0, () => {
      const nextQueue: NasPlaybackQueue = new NasPlaybackQueue();
      nextQueue.setSongs([makeSong('a'), makeSong('b'), makeSong('c')], 'b');
      expect(nextQueue.remove('b')).assertTrue();
      expect(nextQueue.count()).assertEqual(2);
      expect(nextQueue.current()?.id).assertEqual('b');
      expect(nextQueue.next(PlayModeType.LIST)?.id).assertEqual('c');

      const previousQueue: NasPlaybackQueue = new NasPlaybackQueue();
      previousQueue.setSongs([makeSong('a'), makeSong('b'), makeSong('c')], 'b');
      expect(previousQueue.remove('b')).assertTrue();
      expect(previousQueue.previous(PlayModeType.LIST)?.id).assertEqual('a');
    });

    it('removes_current_song_in_single_mode', 0, () => {
      const queue: NasPlaybackQueue = new NasPlaybackQueue();
      queue.setSongs([makeSong('a'), makeSong('b'), makeSong('c')], 'b');
      expect(queue.remove('b')).assertTrue();
      expect(queue.next(PlayModeType.SINGLE)?.id).assertEqual('b');
      expect(queue.previous(PlayModeType.SINGLE)?.id).assertEqual('b');
    });

    it('removes_only_current_song', 0, () => {
      const queue: NasPlaybackQueue = new NasPlaybackQueue();
      queue.setSongs([makeSong('a')], 'a');
      expect(queue.remove('a')).assertTrue();
      expect(queue.count()).assertEqual(0);
      expect(queue.current()?.id).assertEqual('a');
      expect(queue.next(PlayModeType.LIST) === undefined).assertTrue();
      expect(queue.previous(PlayModeType.LIST) === undefined).assertTrue();
    });

    it('rejects_missing_start_song', 0, () => {
      const queue: NasPlaybackQueue = new NasPlaybackQueue();
      expect(queue.setSongs([makeSong('a')], 'missing')).assertFalse();
      expect(queue.count()).assertEqual(0);
    });

    it('shuffle_preview_matches_next_previous_and_returns_back', 0, () => {
      const queue: NasPlaybackQueue = new NasPlaybackQueue();
      expect(queue.setSongs([makeSong('a'), makeSong('b'), makeSong('c'), makeSong('d')], 'b')).assertTrue();
      const nextPeek: Song | undefined = queue.peek(1, PlayModeType.SHUFFLE);
      const nextActual: Song | undefined = queue.next(PlayModeType.SHUFFLE);
      expect(nextPeek !== undefined).assertTrue();
      expect(nextActual !== undefined).assertTrue();
      expect(nextActual?.id).assertEqual(nextPeek?.id);
      const prevPeek: Song | undefined = queue.peek(-1, PlayModeType.SHUFFLE);
      const prevActual: Song | undefined = queue.previous(PlayModeType.SHUFFLE);
      expect(prevActual?.id).assertEqual(prevPeek?.id);
      expect(prevActual?.id).assertEqual('b');
    });

    it('shuffle_cycle_visits_every_song_before_repeat', 0, () => {
      const queue: NasPlaybackQueue = new NasPlaybackQueue();
      expect(queue.setSongs([makeSong('a'), makeSong('b'), makeSong('c'), makeSong('d')], 'a')).assertTrue();
      const visited: string[] = ['a'];
      for (let i = 0; i < 3; i++) {
        const next: Song | undefined = queue.next(PlayModeType.SHUFFLE);
        expect(next !== undefined).assertTrue();
        const id: string = next !== undefined ? next.id : '';
        expect(visited.indexOf(id)).assertEqual(-1);
        visited.push(id);
      }
      expect(queue.next(PlayModeType.SHUFFLE)?.id).assertEqual('a');
    });

    it('shuffle_peek_wraps_at_edges', 0, () => {
      const lastQueue: NasPlaybackQueue = new NasPlaybackQueue();
      expect(lastQueue.setSongs([makeSong('a'), makeSong('b')], 'b')).assertTrue();
      expect(lastQueue.peek(1, PlayModeType.SHUFFLE)?.id).assertEqual('a');
      const firstQueue: NasPlaybackQueue = new NasPlaybackQueue();
      expect(firstQueue.setSongs([makeSong('a'), makeSong('b')], 'a')).assertTrue();
      expect(firstQueue.peek(-1, PlayModeType.SHUFFLE)?.id).assertEqual('b');
    });

    it('repeats_single_song_in_shuffle_mode', 0, () => {
      const queue: NasPlaybackQueue = new NasPlaybackQueue();
      expect(queue.setSongs([makeSong('a')], 'a')).assertTrue();
      expect(queue.peek(1, PlayModeType.SHUFFLE)?.id).assertEqual('a');
      expect(queue.peek(-1, PlayModeType.SHUFFLE)?.id).assertEqual('a');
      expect(queue.next(PlayModeType.SHUFFLE)?.id).assertEqual('a');
      expect(queue.previous(PlayModeType.SHUFFLE)?.id).assertEqual('a');
    });
  });
}
