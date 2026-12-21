import { describe, expect, it } from '@ohos/hypium';
import {
  LOCAL_SCHEMA_VERSION, SchemaAction, schemaAction
} from '../main/ets/service/SchemaVersion';

export default function schemaVersionTest() {
  describe('schema_version', () => {
    it('maps_stored_version_to_action', 0, () => {
      expect(schemaAction(0, LOCAL_SCHEMA_VERSION)).assertEqual(SchemaAction.MIGRATE);
      expect(schemaAction(LOCAL_SCHEMA_VERSION, LOCAL_SCHEMA_VERSION))
        .assertEqual(SchemaAction.CURRENT);
      expect(schemaAction(LOCAL_SCHEMA_VERSION + 1, LOCAL_SCHEMA_VERSION))
        .assertEqual(SchemaAction.DOWNGRADE);
      expect(schemaAction(9, LOCAL_SCHEMA_VERSION)).assertEqual(SchemaAction.MIGRATE);
      expect(schemaAction(10, LOCAL_SCHEMA_VERSION)).assertEqual(SchemaAction.MIGRATE);
      expect(schemaAction(0, 0)).assertEqual(SchemaAction.CURRENT);
    });
  });
}
