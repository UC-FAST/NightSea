import { describe, expect, it } from '@ohos/hypium';
import { PlayModeType } from '../main/ets/model/PlayMode';
import { Song } from '../main/ets/model/Song';
import { WebDavConnection } from '../main/ets/model/WebDavConnection';
import { OnlinePlaybackQueue } from '../main/ets/viewmodel/OnlinePlaybackQueue';
import { WebDavClient } from '../main/ets/service/webdav/WebDavClient';
import { WebDavStreamSource } from '../main/ets/service/webdav/WebDavStreamSource';

function makeSong(id: string): Song {
  const song: Song = new Song();
  song.id = id;
  song.title = id;
  song.onlineOnly = true;
  song.remoteConnectionId = 'nas-1';
  song.sourcePath = `/${id}.mp3`;
  return song;
}

function makeConnection(): WebDavConnection {
  const connection: WebDavConnection = new WebDavConnection();
  connection.id = 'nas-1';
  connection.name = 'Home NAS';
  connection.host = '192.168.1.10';
  connection.port = 0;
  connection.basePath = '/dav';
  connection.username = 'listener';
  connection.useTls = false;
  return connection;
}

export default function onlinePlaybackTest() {
  describe('online_playback', () => {
    it('builds_stream_url_and_basic_auth_header', 0, () => {
      const client: WebDavClient = new WebDavClient(makeConnection(), 'secret');
      const source: WebDavStreamSource = client.streamSource('/Music/a.mp3');
      expect(source.url).assertEqual('http://192.168.1.10/dav/Music/a.mp3');
      expect(source.headers.Authorization.startsWith('Basic ')).assertTrue();
      expect(source.allowSelfSigned).assertFalse();
    });

    it('walks_online_queue_in_list_mode', 0, () => {
      const queue: OnlinePlaybackQueue = new OnlinePlaybackQueue();
      expect(queue.setSongs([makeSong('a'), makeSong('b'), makeSong('c')], 'b')).assertTrue();
      expect(queue.current()?.id).assertEqual('b');
      expect(queue.previous(PlayModeType.LIST)?.id).assertEqual('a');
      expect(queue.next(PlayModeType.LIST)?.id).assertEqual('b');
      expect(queue.next(PlayModeType.LIST)?.id).assertEqual('c');
      expect(queue.next(PlayModeType.LIST) === undefined).assertTrue();
    });

    it('repeats_current_song_in_single_mode', 0, () => {
      const queue: OnlinePlaybackQueue = new OnlinePlaybackQueue();
      queue.setSongs([makeSong('a'), makeSong('b')], 'b');
      expect(queue.next(PlayModeType.SINGLE)?.id).assertEqual('b');
      expect(queue.previous(PlayModeType.SINGLE)?.id).assertEqual('b');
    });

    it('rejects_missing_start_song', 0, () => {
      const queue: OnlinePlaybackQueue = new OnlinePlaybackQueue();
      expect(queue.setSongs([makeSong('a')], 'missing')).assertFalse();
      expect(queue.count()).assertEqual(0);
    });
  });
}
