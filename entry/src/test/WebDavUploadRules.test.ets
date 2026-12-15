import { describe, expect, it } from '@ohos/hypium';
import { Song } from '../main/ets/model/Song';
import {
  filterNasUploadableIds,
  filterNasUploadableSongs,
  isNasUploadableSong,
  isValidWebDavFolderName,
  joinWebDavRemotePath,
  uniqueWebDavUploadName,
  webDavSafeUploadName,
  webDavUploadContentType,
  webDavUploadSourceName
} from '../main/ets/service/webdav/WebDavUploadRules';

function makeSong(id: string, filePath: string): Song {
  const song: Song = new Song();
  song.id = id;
  song.title = id;
  song.filePath = filePath;
  return song;
}

export default function webDavUploadRulesTest() {
  describe('web_dav_upload_rules', () => {
    it('detects_uploadable_songs', 0, () => {
      const local: Song = makeSong('local', '/data/song.mp3');
      const cloud: Song = makeSong('cloud', '/data/cloud.mp3');
      cloud.cloudOnly = true;
      const online: Song = makeSong('online', '/data/online.flac');
      online.onlineOnly = true;
      const missing: Song = makeSong('missing', '');
      expect(isNasUploadableSong(local)).assertTrue();
      expect(isNasUploadableSong(cloud)).assertFalse();
      expect(isNasUploadableSong(online)).assertFalse();
      expect(isNasUploadableSong(missing)).assertFalse();

      const songs: Song[] = [local, cloud, online, missing];
      const filtered: Song[] = filterNasUploadableSongs(songs);
      expect(filtered.length).assertEqual(1);
      expect(filtered[0].id).assertEqual('local');
      const ids: string[] = filterNasUploadableIds(songs, ['local', 'cloud', 'online', 'missing']);
      expect(ids.length).assertEqual(1);
      expect(ids[0]).assertEqual('local');
      const deduped: string[] = filterNasUploadableIds(songs, ['local', 'local', 'cloud']);
      expect(deduped.length).assertEqual(1);
    });

    it('sanitizes_upload_file_names', 0, () => {
      expect(webDavSafeUploadName('Hello World.mp3', 'fallback')).assertEqual('Hello World.mp3');
      expect(webDavSafeUploadName('/Music/Track 1?.flac', 'fallback')).assertEqual('Track 1_.flac');
      expect(webDavSafeUploadName('bad:name\\alias.mp3', 'fallback')).assertEqual('alias.mp3');
      expect(webDavSafeUploadName('', 'nightsea_abc')).assertEqual('nightsea_abc');
      expect(webDavSafeUploadName('..', 'nightsea_abc')).assertEqual('nightsea_abc');
      expect(webDavSafeUploadName('.hidden', 'nightsea_abc')).assertEqual('nightsea_abc');
      expect(webDavSafeUploadName('a/b/c.mp3', 'fallback')).assertEqual('c.mp3');
      const longName: string = `${'x'.repeat(200)}.mp3`;
      const trimmed: string = webDavSafeUploadName(longName, 'fallback');
      expect(trimmed.length <= 120).assertTrue();
      expect(trimmed.endsWith('.mp3')).assertTrue();
    });

    it('derives_source_name_from_song', 0, () => {
      const local: Song = makeSong('local-1', 'file://docs/storage/Users/currentUser/Download/My Song.flac');
      expect(webDavUploadSourceName(local)).assertEqual('My Song.flac');
      const owned: Song = makeSong('local-2', '/data/music/local-2.mp3');
      owned.sourcePath = 'file://docs/storage/Users/currentUser/Download/My Song.flac';
      expect(webDavUploadSourceName(owned)).assertEqual('My Song.flac');
      const fromNas: Song = makeSong('local-3', '/data/music/local-3.flac');
      fromNas.sourcePath = 'webdav://nas-1/Music/Star Sky - Two Steps From Hell.flac';
      expect(webDavUploadSourceName(fromNas)).assertEqual('Star Sky - Two Steps From Hell.flac');
      const fallback: Song = makeSong('id:with/slash', '');
      expect(webDavUploadSourceName(fallback)).assertEqual('nightsea_id_with_slash');
    });

    it('renames_duplicate_remote_names', 0, () => {
      const taken: Set<string> = new Set<string>();
      const first: string = uniqueWebDavUploadName('Song.mp3', taken);
      expect(first).assertEqual('Song.mp3');
      taken.add(first.toLowerCase());
      const second: string = uniqueWebDavUploadName('song.MP3', taken);
      expect(second).assertEqual('song (1).MP3');
      taken.add(second.toLowerCase());
      const third: string = uniqueWebDavUploadName('SONG.mp3', taken);
      expect(third).assertEqual('SONG (2).mp3');
      const noExtTaken: Set<string> = new Set<string>();
      noExtTaken.add('track');
      expect(uniqueWebDavUploadName('track', noExtTaken)).assertEqual('track (1)');
      const existing: Set<string> = new Set<string>();
      existing.add('album (1).flac');
      existing.add('album.flac');
      expect(uniqueWebDavUploadName('album.flac', existing)).assertEqual('album (2).flac');
    });

    it('maps_content_types', 0, () => {
      expect(webDavUploadContentType('a.mp3')).assertEqual('audio/mpeg');
      expect(webDavUploadContentType('a.FLAC')).assertEqual('audio/flac');
      expect(webDavUploadContentType('a.wav')).assertEqual('audio/wav');
      expect(webDavUploadContentType('a.m4a')).assertEqual('audio/mp4');
      expect(webDavUploadContentType('a.mp4')).assertEqual('audio/mp4');
      expect(webDavUploadContentType('a.aac')).assertEqual('audio/aac');
      expect(webDavUploadContentType('a.ogg')).assertEqual('audio/ogg');
      expect(webDavUploadContentType('a.oga')).assertEqual('audio/ogg');
      expect(webDavUploadContentType('a.opus')).assertEqual('audio/opus');
      expect(webDavUploadContentType('a.bin')).assertEqual('application/octet-stream');
      expect(webDavUploadContentType('noext')).assertEqual('application/octet-stream');
    });

    it('joins_remote_paths_and_validates_folder_names', 0, () => {
      expect(joinWebDavRemotePath('/', 'Song.mp3')).assertEqual('/Song.mp3');
      expect(joinWebDavRemotePath('/Music/Album', 'Song.mp3')).assertEqual('/Music/Album/Song.mp3');
      expect(joinWebDavRemotePath('/Music//Album/', 'Song.mp3')).assertEqual('/Music/Album/Song.mp3');
      expect(isValidWebDavFolderName('NightSeaUploadTest')).assertTrue();
      expect(isValidWebDavFolderName('专辑 2026')).assertTrue();
      expect(isValidWebDavFolderName('')).assertFalse();
      expect(isValidWebDavFolderName('  ')).assertFalse();
      expect(isValidWebDavFolderName('.')).assertFalse();
      expect(isValidWebDavFolderName('..')).assertFalse();
      expect(isValidWebDavFolderName('a/b')).assertFalse();
      expect(isValidWebDavFolderName('a\\b')).assertFalse();
      expect(isValidWebDavFolderName('a:b')).assertFalse();
      expect(isValidWebDavFolderName('a'.repeat(101))).assertFalse();
    });
  });
}
