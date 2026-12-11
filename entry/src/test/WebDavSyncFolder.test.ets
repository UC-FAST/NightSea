import { describe, expect, it } from '@ohos/hypium';
import {
  isSourceUnderSyncRoot,
  isSyncFolderOverlap,
  normalizeWebDavSyncFolder,
  syncFolderKey,
  syncFolderRootKey,
  WebDavSyncFolder
} from '../main/ets/model/WebDavSyncFolder';

function makeFolder(connectionId: string, remotePath: string): WebDavSyncFolder {
  const folder: WebDavSyncFolder = new WebDavSyncFolder();
  folder.connectionId = connectionId;
  folder.remotePath = remotePath;
  return folder;
}

export default function webDavSyncFolderTest() {
  describe('web_dav_sync_folder', () => {
    it('normalizes_sync_folder_path_and_defaults', 0, () => {
      const folder: WebDavSyncFolder = new WebDavSyncFolder();
      folder.connectionId = ' nas-1 ';
      folder.remotePath = 'Music//Album/';
      const normalized: WebDavSyncFolder = normalizeWebDavSyncFolder(folder);
      expect(normalized.connectionId).assertEqual('nas-1');
      expect(normalized.remotePath).assertEqual('/Music/Album');
      expect(normalized.displayName).assertEqual('Album');
      expect(normalized.autoSync).assertTrue();
      expect(normalized.lastSyncAt).assertEqual(0);
    });

    it('builds_sync_keys_and_matches_source_prefix', 0, () => {
      expect(syncFolderKey('nas-1', '/Music/')).assertEqual('nas-1|/Music');
      expect(syncFolderRootKey('nas-1', '/Music/')).assertEqual('webdav://nas-1/Music');
      const root: string = syncFolderRootKey('nas-1', '/Music/');
      expect(isSourceUnderSyncRoot('webdav://nas-1/Music/a.mp3', root)).assertTrue();
      expect(isSourceUnderSyncRoot('webdav://nas-1/Music/Album/a.mp3', root)).assertTrue();
      expect(isSourceUnderSyncRoot('webdav://nas-1/Music2/a.mp3', root)).assertFalse();
      expect(isSourceUnderSyncRoot('', root)).assertFalse();
      expect(isSourceUnderSyncRoot('webdav://nas-1/Music/a.mp3', syncFolderRootKey('nas-1', '/')))
        .assertTrue();
    });

    it('rejects_same_and_nested_sync_roots', 0, () => {
      const music: WebDavSyncFolder = makeFolder('nas-1', '/Music');
      const album: WebDavSyncFolder = makeFolder('nas-1', '/Music/Album');
      const other: WebDavSyncFolder = makeFolder('nas-2', '/Music');
      expect(isSyncFolderOverlap(music, music)).assertTrue();
      expect(isSyncFolderOverlap(music, album)).assertTrue();
      expect(isSyncFolderOverlap(album, music)).assertTrue();
      expect(isSyncFolderOverlap(music, other)).assertFalse();
      expect(isSyncFolderOverlap(makeFolder('nas-1', '/'), music)).assertTrue();
      expect(isSyncFolderOverlap(makeFolder('nas-1', '/Video'), music)).assertFalse();
    });
  });
}
