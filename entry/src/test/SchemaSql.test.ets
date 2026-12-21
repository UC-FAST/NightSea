import { describe, expect, it } from '@ohos/hypium';
import {
  CREATE_BLOCKED_STATES_SQL, CREATE_NAS_CONNECTIONS_MIGRATE_SQL, CREATE_NAS_CONNECTIONS_SQL,
  CREATE_PLAYLISTS_MIGRATE_SQL, CREATE_PLAYLISTS_SQL, CREATE_PLAYLIST_MEMBERS_MIGRATE_SQL,
  CREATE_PLAYLIST_MEMBERS_SQL, CREATE_SONG_COVERS_MIGRATE_SQL, CREATE_SONG_COVERS_SQL,
  CREATE_SONG_FILES_SQL, CREATE_SONG_LYRICS_SQL, CREATE_SONG_META_SQL, NAS_CONNECTION_COLUMNS,
  PLAYLIST_COLUMNS, PLAYLIST_MEMBER_COLUMNS, SONG_COVER_COLUMNS, SONG_FILE_COLUMNS,
  SONG_LYRIC_COLUMNS, SONG_META_COLUMNS
} from '../main/ets/service/SchemaSql';

const NAS_CONNECTION_DEFINITION: string =
  'id TEXT PRIMARY KEY, name TEXT, protocol TEXT, host TEXT, port INTEGER, rootPath TEXT, username TEXT, ' +
    'useTls INTEGER, allowSelfSigned INTEGER, password TEXT, hasPassword INTEGER, updatedAt INTEGER, ' +
    'protocolConfig TEXT, deleted INTEGER';

function assertColumns(sql: string, columns: string[]): void {
  for (let i = 0; i < columns.length; i++) {
    expect(sql.indexOf(columns[i]) >= 0).assertTrue();
  }
}

export default function schemaSqlTest() {
  describe('schema_sql', () => {
    it('keeps_column_order', 0, () => {
      expect(SONG_META_COLUMNS.join(',')).assertEqual(
        'songKey,title,artist,album,durationSec,sizeBytes,playCount,contentHash,folder,updatedAt,' +
          'loudnessLufs,loudnessPeak');
      expect(SONG_FILE_COLUMNS.join(',')).assertEqual('songKey,cloudPath,fileName,sizeBytes,updatedAt');
      expect(PLAYLIST_COLUMNS.join(',')).assertEqual('id,name,createdAt,updatedAt');
      expect(SONG_COVER_COLUMNS.join(',')).assertEqual('songKey,cloudPath,sizeBytes,updatedAt');
      expect(PLAYLIST_MEMBER_COLUMNS.join(',')).assertEqual('id,playlistId,songKey,member,updatedAt');
      expect(SONG_LYRIC_COLUMNS.join(',')).assertEqual(
        'songKey,content,sourceType,sourceDetail,cleared,updatedAt');
      expect(NAS_CONNECTION_COLUMNS.join(',')).assertEqual(
        'id,name,protocol,host,port,rootPath,username,useTls,allowSelfSigned,password,hasPassword,updatedAt,protocolConfig,deleted');
    });

    it('keeps_local_migrate_tables_aligned', 0, () => {
      expect(CREATE_SONG_COVERS_MIGRATE_SQL.indexOf('songcovers_migrate') >= 0).assertTrue();
      expect(CREATE_PLAYLIST_MEMBERS_MIGRATE_SQL.indexOf('playlistmembers_migrate') >= 0).assertTrue();
      expect(CREATE_NAS_CONNECTIONS_MIGRATE_SQL.indexOf('nasconnections_migrate') >= 0).assertTrue();
      // 重建表必须与云同步 schema 完全同序，password 不能在 updatedAt 之后。
      expect(CREATE_NAS_CONNECTIONS_MIGRATE_SQL.indexOf(NAS_CONNECTION_DEFINITION) >= 0).assertTrue();
      assertColumns(CREATE_SONG_COVERS_MIGRATE_SQL, SONG_COVER_COLUMNS);
      assertColumns(CREATE_PLAYLIST_MEMBERS_MIGRATE_SQL, PLAYLIST_MEMBER_COLUMNS);
      assertColumns(CREATE_NAS_CONNECTIONS_MIGRATE_SQL, NAS_CONNECTION_COLUMNS);
    });

    it('keeps_table_names_and_columns', 0, () => {
      expect(CREATE_SONG_META_SQL.indexOf('songmeta') >= 0).assertTrue();
      expect(CREATE_SONG_FILES_SQL.indexOf('songfiles') >= 0).assertTrue();
      expect(CREATE_SONG_COVERS_SQL.indexOf('songcovers') >= 0).assertTrue();
      expect(CREATE_PLAYLIST_MEMBERS_SQL.indexOf('playlistmembers') >= 0).assertTrue();
      expect(CREATE_BLOCKED_STATES_SQL.indexOf('blockedstates') >= 0).assertTrue();
      expect(CREATE_NAS_CONNECTIONS_SQL.indexOf('nasconnections') >= 0).assertTrue();
      expect(CREATE_NAS_CONNECTIONS_SQL.indexOf('protocol') >= 0).assertTrue();
      expect(CREATE_NAS_CONNECTIONS_SQL.indexOf('password') >= 0).assertTrue();
      expect(CREATE_NAS_CONNECTIONS_SQL.indexOf('hasPassword') >= 0).assertTrue();
      expect(CREATE_NAS_CONNECTIONS_SQL.indexOf('protocolConfig') >= 0).assertTrue();
      expect(CREATE_NAS_CONNECTIONS_SQL.indexOf('deleted') >= 0).assertTrue();
      expect(CREATE_NAS_CONNECTIONS_SQL.indexOf(NAS_CONNECTION_DEFINITION) >= 0).assertTrue();
      expect(CREATE_PLAYLISTS_SQL.indexOf('playlists') >= 0).assertTrue();
      expect(CREATE_PLAYLISTS_MIGRATE_SQL.indexOf('playlists_migrate') >= 0).assertTrue();
      expect(CREATE_SONG_LYRICS_SQL.indexOf('songlyrics') >= 0).assertTrue();
      assertColumns(CREATE_SONG_META_SQL, SONG_META_COLUMNS);
      assertColumns(CREATE_SONG_FILES_SQL, SONG_FILE_COLUMNS);
      assertColumns(CREATE_PLAYLISTS_SQL, PLAYLIST_COLUMNS);
      assertColumns(CREATE_SONG_LYRICS_SQL, SONG_LYRIC_COLUMNS);
      assertColumns(CREATE_NAS_CONNECTIONS_SQL, NAS_CONNECTION_COLUMNS);
    });
  });
}
