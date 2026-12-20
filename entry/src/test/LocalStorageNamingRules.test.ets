import { describe, expect, it } from '@ohos/hypium';
import {
  LEGACY_AUTO_SYNC_FOLDER_KEYS_KEY,
  LEGACY_FOLDER_URI_KEY,
  LEGACY_FOLDER_URIS_KEY,
  LEGACY_SECRET_ALIAS_PREFIX,
  LEGACY_TAB_TEMP_DIR_NAME,
  LEGACY_TEMP_DIR_NAME,
  legacyRemoteSecretAlias,
  legacyTempDirName,
  MUSIC_FOLDER_AUTO_SYNC_KEYS_KEY,
  MUSIC_FOLDER_URIS_KEY,
  pickPrefsRawValue,
  REMOTE_SECRET_ALIAS_PREFIX,
  REMOTE_TAB_TEMP_DIR_NAME,
  REMOTE_TEMP_DIR_NAME,
  remoteSecretAlias
} from '../main/ets/common/LocalStorageNamingRules';

export default function localStorageNamingRulesTest() {
  describe('local_storage_naming_rules', () => {
    it('maps_temp_dirs_to_legacy_names', 0, () => {
      expect(REMOTE_TEMP_DIR_NAME).assertEqual('remote');
      expect(REMOTE_TAB_TEMP_DIR_NAME).assertEqual('remote-tab');
      expect(LEGACY_TEMP_DIR_NAME).assertEqual('webdav');
      expect(LEGACY_TAB_TEMP_DIR_NAME).assertEqual('webdav-tab');
      expect(legacyTempDirName('remote')).assertEqual('webdav');
      expect(legacyTempDirName('remote-tab')).assertEqual('webdav-tab');
      expect(legacyTempDirName('other')).assertEqual('');
      expect(legacyTempDirName('')).assertEqual('');
    });

    it('builds_remote_and_legacy_secret_aliases', 0, () => {
      expect(REMOTE_SECRET_ALIAS_PREFIX).assertEqual('nightsea.remote.');
      expect(LEGACY_SECRET_ALIAS_PREFIX).assertEqual('nightsea.webdav.');
      expect(remoteSecretAlias('c1')).assertEqual('nightsea.remote.c1');
      expect(legacyRemoteSecretAlias('c1')).assertEqual('nightsea.webdav.c1');
    });

    it('defines_folder_preference_keys', 0, () => {
      expect(MUSIC_FOLDER_URIS_KEY).assertEqual('musicFolderUris');
      expect(LEGACY_FOLDER_URIS_KEY).assertEqual('folderUris');
      expect(LEGACY_FOLDER_URI_KEY).assertEqual('folderUri');
      expect(MUSIC_FOLDER_AUTO_SYNC_KEYS_KEY).assertEqual('musicFolderAutoSyncKeys');
      expect(LEGACY_AUTO_SYNC_FOLDER_KEYS_KEY).assertEqual('autoSyncFolderKeys');
    });

    it('prefers_non_empty_new_prefs_value', 0, () => {
      expect(pickPrefsRawValue('new', 'legacy')).assertEqual('new');
      expect(pickPrefsRawValue('', 'legacy')).assertEqual('legacy');
      expect(pickPrefsRawValue('', '')).assertEqual('');
      expect(pickPrefsRawValue('new', '')).assertEqual('new');
    });
  });
}
