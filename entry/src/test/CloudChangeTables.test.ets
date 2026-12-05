import { describe, expect, it } from '@ohos/hypium';
import { expandCloudChangedTables } from '../main/ets/service/cloud/CloudChangeTables';
import {
  TABLE_PLAYLISTS, TABLE_SONG_COVERS, TABLE_SONG_FILES, TABLE_SONG_META
} from '../main/ets/service/cloud/CloudTableDefinitions';

const REGISTERED: string[] = [
  TABLE_PLAYLISTS, TABLE_SONG_META, TABLE_SONG_FILES, TABLE_SONG_COVERS
];

function assertContains(tables: string[], expected: string[]): void {
  expect(tables.length).assertEqual(expected.length);
  for (const table of expected) {
    expect(tables.indexOf(table) >= 0).assertTrue();
  }
}

export default function cloudChangeTablesTest() {
  describe('CloudChangeTables', () => {
    it('song_meta_change_expands_to_media_group', 0, () => {
      assertContains(expandCloudChangedTables([TABLE_SONG_META], REGISTERED),
        [TABLE_SONG_META, TABLE_SONG_FILES, TABLE_SONG_COVERS]);
    });

    it('song_files_change_expands_to_media_group', 0, () => {
      assertContains(expandCloudChangedTables([TABLE_SONG_FILES], REGISTERED),
        [TABLE_SONG_META, TABLE_SONG_FILES, TABLE_SONG_COVERS]);
    });

    it('song_covers_change_expands_to_media_group', 0, () => {
      assertContains(expandCloudChangedTables([TABLE_SONG_COVERS], REGISTERED),
        [TABLE_SONG_META, TABLE_SONG_FILES, TABLE_SONG_COVERS]);
    });

    it('non_media_change_is_not_expanded', 0, () => {
      assertContains(expandCloudChangedTables([TABLE_PLAYLISTS], REGISTERED),
        [TABLE_PLAYLISTS]);
    });

    it('mixed_change_dedupes_media_group', 0, () => {
      assertContains(expandCloudChangedTables(
        [TABLE_SONG_FILES, TABLE_PLAYLISTS, TABLE_SONG_META], REGISTERED),
      [TABLE_SONG_META, TABLE_SONG_FILES, TABLE_SONG_COVERS, TABLE_PLAYLISTS]);
    });

    it('unregistered_song_files_is_skipped', 0, () => {
      const registered: string[] = [TABLE_PLAYLISTS, TABLE_SONG_META, TABLE_SONG_COVERS];
      assertContains(expandCloudChangedTables([TABLE_SONG_FILES], registered),
        [TABLE_SONG_META, TABLE_SONG_COVERS]);
    });

    it('unknown_change_returns_empty', 0, () => {
      assertContains(expandCloudChangedTables(['unknown'], REGISTERED), []);
    });
  });
}
