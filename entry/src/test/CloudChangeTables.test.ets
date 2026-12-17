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
    it('expands_each_media_table_to_media_group', 0, () => {
      const media: string[] = [TABLE_SONG_META, TABLE_SONG_FILES, TABLE_SONG_COVERS];
      for (const table of media) {
        assertContains(expandCloudChangedTables([table], REGISTERED),
          [TABLE_SONG_META, TABLE_SONG_FILES, TABLE_SONG_COVERS]);
      }
    });

    it('handles_non_media_mixed_unregistered_and_unknown_changes', 0, () => {
      const inputs: string[][] = [
        [TABLE_PLAYLISTS],
        [TABLE_SONG_FILES, TABLE_PLAYLISTS, TABLE_SONG_META],
        [TABLE_SONG_FILES],
        ['unknown']
      ];
      const registered: string[][] = [
        REGISTERED,
        REGISTERED,
        [TABLE_PLAYLISTS, TABLE_SONG_META, TABLE_SONG_COVERS],
        REGISTERED
      ];
      const expected: string[][] = [
        [TABLE_PLAYLISTS],
        [TABLE_SONG_META, TABLE_SONG_FILES, TABLE_SONG_COVERS, TABLE_PLAYLISTS],
        [TABLE_SONG_META, TABLE_SONG_COVERS],
        []
      ];
      for (let i = 0; i < inputs.length; i++) {
        assertContains(expandCloudChangedTables(inputs[i], registered[i]), expected[i]);
      }
    });
  });
}
