import { describe, expect, it } from '@ohos/hypium';
import {
  CREATE_BLOCKED_STATES_SQL, CREATE_PLAYLISTS_MIGRATE_SQL, CREATE_PLAYLISTS_SQL, CREATE_PLAYLIST_MEMBERS_SQL,
  CREATE_SONG_COVERS_SQL, CREATE_SONG_FILES_SQL, CREATE_SONG_META_SQL, PLAYLIST_COLUMNS, SONG_FILE_COLUMNS,
  SONG_META_COLUMNS
} from '../main/ets/service/SchemaSql';

function assertColumns(sql: string, columns: string[]): void {
  for (let i = 0; i < columns.length; i++) {
    expect(sql.indexOf(columns[i]) >= 0).assertTrue();
  }
}

export default function schemaSqlTest() {
  describe('schema_sql', () => {
    it('keeps_column_order', 0, () => {
      expect(SONG_META_COLUMNS.join(',')).assertEqual(
        'songKey,title,artist,album,durationSec,sizeBytes,playCount,contentHash,folder,updatedAt');
      expect(SONG_FILE_COLUMNS.join(',')).assertEqual('songKey,cloudPath,fileName,sizeBytes,updatedAt');
      expect(PLAYLIST_COLUMNS.join(',')).assertEqual('id,name,createdAt,updatedAt');
    });

    it('keeps_table_names_and_columns', 0, () => {
      expect(CREATE_SONG_META_SQL.indexOf('songmeta') >= 0).assertTrue();
      expect(CREATE_SONG_FILES_SQL.indexOf('songfiles') >= 0).assertTrue();
      expect(CREATE_SONG_COVERS_SQL.indexOf('songcovers') >= 0).assertTrue();
      expect(CREATE_PLAYLIST_MEMBERS_SQL.indexOf('playlistmembers') >= 0).assertTrue();
      expect(CREATE_BLOCKED_STATES_SQL.indexOf('blockedstates') >= 0).assertTrue();
      expect(CREATE_PLAYLISTS_SQL.indexOf('playlists') >= 0).assertTrue();
      expect(CREATE_PLAYLISTS_MIGRATE_SQL.indexOf('playlists_migrate') >= 0).assertTrue();
      assertColumns(CREATE_SONG_META_SQL, SONG_META_COLUMNS);
      assertColumns(CREATE_SONG_FILES_SQL, SONG_FILE_COLUMNS);
      assertColumns(CREATE_PLAYLISTS_SQL, PLAYLIST_COLUMNS);
    });
  });
}
