import { describe, expect, it } from '@ohos/hypium';
import { Song } from '../main/ets/model/Song';
import {
  canNasUploadBackToTargets,
  filterNasUploadableIdsByLookup,
  isNasUploadableSong,
  isValidNasFolderName,
  joinNasRemotePath,
  resolveNasUploadConnectionId,
  uniqueNasUploadName,
  nasUploadSafeName,
  nasUploadSourceName,
  nasUploadTempName
} from '../main/ets/service/nas/NasUploadRules';

function makeSong(id: string, filePath: string): Song {
  const song: Song = new Song();
  song.id = id;
  song.title = id;
  song.filePath = filePath;
  return song;
}

export default function nasUploadRulesTest() {
  describe('nas_upload_rules', () => {
    it('detects_uploadable_songs', 0, () => {
      const local: Song = makeSong('local', '/data/song.mp3');
      const cloud: Song = makeSong('cloud', '/data/cloud.mp3');
      cloud.cloudOnly = true;
      const online: Song = makeSong('online', '/data/online.flac');
      online.remoteOnly = true;
      const missing: Song = makeSong('missing', '');
      expect(isNasUploadableSong(local)).assertTrue();
      expect(isNasUploadableSong(cloud)).assertFalse();
      expect(isNasUploadableSong(online)).assertFalse();
      expect(isNasUploadableSong(missing)).assertFalse();

      const byId: Map<string, Song> = new Map<string, Song>();
      byId.set('local', local);
      byId.set('cloud', cloud);
      byId.set('online', online);
      byId.set('missing', missing);
      const ordered: string[] = filterNasUploadableIdsByLookup(
        ['local', 'cloud', 'local', 'unknown', 'online', 'missing'], (id: string): Song | undefined => byId.get(id));
      expect(ordered.length).assertEqual(1);
      expect(ordered[0]).assertEqual('local');
    });

    it('resolves_default_nas_upload_connection', 0, () => {
      expect(resolveNasUploadConnectionId('explicit', ['only'])).assertEqual('explicit');
      expect(resolveNasUploadConnectionId('explicit', [])).assertEqual('explicit');
      expect(resolveNasUploadConnectionId('', ['only'])).assertEqual('only');
      expect(resolveNasUploadConnectionId('', ['a', 'b'])).assertEqual('');
      expect(resolveNasUploadConnectionId('', [])).assertEqual('');
    });

    it('decides_nas_upload_root_back_to_targets', 0, () => {
      expect(canNasUploadBackToTargets(true, false, true, '/')).assertTrue();
      expect(canNasUploadBackToTargets(false, false, true, '/')).assertFalse();
      expect(canNasUploadBackToTargets(true, true, true, '/')).assertFalse();
      expect(canNasUploadBackToTargets(true, false, false, '/')).assertFalse();
      expect(canNasUploadBackToTargets(true, false, true, '/Music')).assertFalse();
    });

    it('sanitizes_upload_file_names', 0, () => {
      expect(nasUploadSafeName('Hello World.mp3', 'fallback')).assertEqual('Hello World.mp3');
      expect(nasUploadSafeName('/Music/Track 1?.flac', 'fallback')).assertEqual('Track 1_.flac');
      expect(nasUploadSafeName('bad:name\\alias.mp3', 'fallback')).assertEqual('alias.mp3');
      expect(nasUploadSafeName('', 'nightsea_abc')).assertEqual('nightsea_abc');
      expect(nasUploadSafeName('..', 'nightsea_abc')).assertEqual('nightsea_abc');
      expect(nasUploadSafeName('.hidden', 'nightsea_abc')).assertEqual('nightsea_abc');
      expect(nasUploadSafeName('a/b/c.mp3', 'fallback')).assertEqual('c.mp3');
      const longName: string = `${'x'.repeat(200)}.mp3`;
      const trimmed: string = nasUploadSafeName(longName, 'fallback');
      expect(trimmed.length <= 120).assertTrue();
      expect(trimmed.endsWith('.mp3')).assertTrue();
    });

    it('derives_source_name_from_song', 0, () => {
      const local: Song = makeSong('local-1', 'file://docs/storage/Users/currentUser/Download/My Song.flac');
      expect(nasUploadSourceName(local)).assertEqual('My Song.flac');
      const owned: Song = makeSong('local-2', '/data/music/local-2.mp3');
      owned.sourcePath = 'file://docs/storage/Users/currentUser/Download/My Song.flac';
      expect(nasUploadSourceName(owned)).assertEqual('My Song.flac');
      const fromNas: Song = makeSong('local-3', '/data/music/local-3.flac');
      fromNas.sourcePath = 'webdav://nas-1/Music/Star Sky - Two Steps From Hell.flac';
      expect(nasUploadSourceName(fromNas)).assertEqual('Star Sky - Two Steps From Hell.flac');
      const fallback: Song = makeSong('id:with/slash', '');
      expect(nasUploadSourceName(fallback)).assertEqual('nightsea_id_with_slash');
    });

    it('renames_duplicate_remote_names', 0, () => {
      const taken: Set<string> = new Set<string>();
      const first: string = uniqueNasUploadName('Song.mp3', taken);
      expect(first).assertEqual('Song.mp3');
      taken.add(first.toLowerCase());
      const second: string = uniqueNasUploadName('song.MP3', taken);
      expect(second).assertEqual('song (1).MP3');
      taken.add(second.toLowerCase());
      const third: string = uniqueNasUploadName('SONG.mp3', taken);
      expect(third).assertEqual('SONG (2).mp3');
      const noExtTaken: Set<string> = new Set<string>();
      noExtTaken.add('track');
      expect(uniqueNasUploadName('track', noExtTaken)).assertEqual('track (1)');
      const existing: Set<string> = new Set<string>();
      existing.add('album (1).flac');
      existing.add('album.flac');
      expect(uniqueNasUploadName('album.flac', existing)).assertEqual('album (2).flac');
    });

    it('joins_remote_paths_and_validates_folder_names', 0, () => {
      expect(joinNasRemotePath('/', 'Song.mp3')).assertEqual('/Song.mp3');
      expect(joinNasRemotePath('/Music/Album', 'Song.mp3')).assertEqual('/Music/Album/Song.mp3');
      expect(joinNasRemotePath('/Music//Album/', 'Song.mp3')).assertEqual('/Music/Album/Song.mp3');
      expect(isValidNasFolderName('NightSeaUploadTest')).assertTrue();
      expect(isValidNasFolderName('专辑 2026')).assertTrue();
      expect(isValidNasFolderName('')).assertFalse();
      expect(isValidNasFolderName('  ')).assertFalse();
      expect(isValidNasFolderName('.')).assertFalse();
      expect(isValidNasFolderName('..')).assertFalse();
      expect(isValidNasFolderName('a/b')).assertFalse();
      expect(isValidNasFolderName('a\\b')).assertFalse();
      expect(isValidNasFolderName('a:b')).assertFalse();
      expect(isValidNasFolderName('a'.repeat(101))).assertFalse();
    });

    it('builds_sanitized_hidden_temp_upload_names', 0, () => {
      expect(nasUploadTempName('AbC-123')).assertEqual('.nightsea-upload-abc-123.part');
      expect(nasUploadTempName('a b/c..d')).assertEqual('.nightsea-upload-abcd.part');
      expect(nasUploadTempName('')).assertEqual('.nightsea-upload-x.part');
      expect(nasUploadTempName('***')).assertEqual('.nightsea-upload-x.part');
      const longSeed: string = 'abcdefghijklmnopqrstuvwxyz0123456789abcdefghijklmnopqrstuvwxyz';
      expect(nasUploadTempName(longSeed))
        .assertEqual('.nightsea-upload-abcdefghijklmnopqrstuvwxyz0123456789abcd.part');
      expect(joinNasRemotePath('/Music', nasUploadTempName('seed')))
        .assertEqual('/Music/.nightsea-upload-seed.part');
      expect(joinNasRemotePath('/', nasUploadTempName('seed')))
        .assertEqual('/.nightsea-upload-seed.part');
    });
  });
}
