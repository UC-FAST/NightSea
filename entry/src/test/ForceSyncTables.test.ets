import { describe, expect, it } from '@ohos/hypium';
import { forceUploadTables } from '../main/ets/service/cloud/ForceSyncTables';

export default function forceSyncTablesTest() {
  describe('force_sync_tables', () => {
    it('includes_nas_connections', 0, () => {
      const tables: string[] = forceUploadTables();
      expect(tables.indexOf('playlists') >= 0).assertTrue();
      expect(tables.indexOf('playlistmembers') >= 0).assertTrue();
      expect(tables.indexOf('songmeta') >= 0).assertTrue();
      expect(tables.indexOf('nasconnections') >= 0).assertTrue();
      expect(tables.length).assertEqual(4);
    });
  });
}
