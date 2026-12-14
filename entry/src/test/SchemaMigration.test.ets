import { describe, expect, it } from '@ohos/hypium';
import {
  buildColumnCopyPlan, ColumnCopyPlan, columnsMatch
} from '../main/ets/service/SchemaMigration';

function makeDefaults(pairs: string[][]): Map<string, string> {
  const map: Map<string, string> = new Map<string, string>();
  for (let i = 0; i < pairs.length; i++) {
    map.set(pairs[i][0], pairs[i][1]);
  }
  return map;
}

export default function schemaMigrationTest() {
  describe('schema_migration', () => {
    it('detects_exact_column_order', 0, () => {
      expect(columnsMatch(['a', 'b'], ['a', 'b'])).assertTrue();
      expect(columnsMatch(['b', 'a'], ['a', 'b'])).assertFalse();
      expect(columnsMatch(['a'], ['a', 'b'])).assertFalse();
      expect(columnsMatch([], [])).assertTrue();
    });

    it('maps_legacy_playlist_member_to_one', 0, () => {
      const defaults: Map<string, string> = makeDefaults([['member', '1'], ['updatedAt', '0']]);
      const plan: ColumnCopyPlan | undefined = buildColumnCopyPlan(
        ['id', 'playlistId', 'songKey', 'member', 'updatedAt'],
        ['id', 'playlistId', 'songKey', 'position', 'updatedAt'], 'id', defaults);
      expect(plan !== undefined).assertTrue();
      if (plan !== undefined) {
        expect(plan.targets.join(',')).assertEqual('id,playlistId,songKey,member,updatedAt');
        expect(plan.sources.join(',')).assertEqual('id,playlistId,songKey,1,updatedAt');
      }
    });

    it('maps_missing_cover_columns_to_defaults', 0, () => {
      const defaults: Map<string, string> = makeDefaults([
        ['cloudPath', "''"], ['sizeBytes', '0'], ['updatedAt', '0']
      ]);
      const plan: ColumnCopyPlan | undefined = buildColumnCopyPlan(
        ['songKey', 'cloudPath', 'sizeBytes', 'updatedAt'],
        ['songKey', 'coverPath', 'updatedAt'], 'songKey', defaults);
      expect(plan !== undefined).assertTrue();
      if (plan !== undefined) {
        expect(plan.targets.join(',')).assertEqual('songKey,cloudPath,sizeBytes,updatedAt');
        expect(plan.sources.join(',')).assertEqual("songKey,'',0,updatedAt");
      }
    });

    it('aborts_when_primary_key_missing', 0, () => {
      const defaults: Map<string, string> = new Map<string, string>();
      expect(buildColumnCopyPlan(['id', 'name'], ['name'], 'id', defaults)).assertUndefined();
    });

    it('falls_back_to_null_without_default', 0, () => {
      const defaults: Map<string, string> = new Map<string, string>();
      const plan: ColumnCopyPlan | undefined =
        buildColumnCopyPlan(['id', 'extra'], ['id'], 'id', defaults);
      expect(plan !== undefined).assertTrue();
      if (plan !== undefined) {
        expect(plan.sources.join(',')).assertEqual('id,NULL');
      }
    });

    it('rebuilds_nas_connection_metadata_in_canonical_order', 0, () => {
      const defaults: Map<string, string> = new Map<string, string>();
      defaults.set('protocol', "'webdav'");
      defaults.set('password', 'NULL');
      defaults.set('hasPassword', '0');
      defaults.set('protocolConfig', "'{}'");
      const expected: string[] = [
        'id', 'name', 'protocol', 'host', 'port', 'rootPath', 'username',
        'useTls', 'allowSelfSigned', 'password', 'hasPassword', 'updatedAt', 'protocolConfig'
      ];
      // 旧表必须先执行 RENAME COLUMN basePath TO rootPath，再按 canonical 列重建。
      const legacyColumns: string[] = [
        'id', 'name', 'protocol', 'host', 'port', 'basePath', 'username',
        'useTls', 'allowSelfSigned', 'password', 'hasPassword', 'updatedAt'
      ];
      expect(columnsMatch(legacyColumns, expected)).assertFalse();

      const v5Plan: ColumnCopyPlan | undefined = buildColumnCopyPlan(expected,
        ['id', 'name', 'host', 'port', 'rootPath', 'username',
          'useTls', 'allowSelfSigned', 'password', 'updatedAt'], 'id', defaults);
      expect(v5Plan !== undefined).assertTrue();
      if (v5Plan !== undefined) {
        expect(v5Plan.targets.join(',')).assertEqual(expected.join(','));
        expect(v5Plan.sources.join(',')).assertEqual(
          'id,name,\'webdav\',host,port,rootPath,username,useTls,allowSelfSigned,password,0,updatedAt,\'{}\'');
      }

      const v4Plan: ColumnCopyPlan | undefined = buildColumnCopyPlan(expected,
        ['id', 'name', 'host', 'port', 'rootPath', 'username',
          'useTls', 'allowSelfSigned', 'updatedAt'], 'id', defaults);
      expect(v4Plan !== undefined).assertTrue();
      if (v4Plan !== undefined) {
        expect(v4Plan.sources.join(',')).assertEqual(
          'id,name,\'webdav\',host,port,rootPath,username,useTls,allowSelfSigned,NULL,0,updatedAt,\'{}\'');
      }
    });
  });
}
