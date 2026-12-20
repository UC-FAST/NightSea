import { describe, expect, it } from '@ohos/hypium';
import { NasConnection } from '../main/ets/model/NasConnection';
import { findSavedNasConnection, isSelfSignedTlsFor } from '../main/ets/service/nas/NasStreamRules';

function makeTlsConnection(id: string, useTls: boolean, allowSelfSigned: boolean): NasConnection {
  const connection: NasConnection = new NasConnection();
  connection.id = id;
  connection.name = id;
  connection.host = 'nas.local';
  connection.useTls = useTls;
  connection.allowSelfSigned = allowSelfSigned;
  return connection;
}

export default function nasStreamRulesTest() {
  describe('nas_stream_rules', () => {
    it('self_signed_tls_resolution', 0, () => {
      const connections: NasConnection[] = [
        makeTlsConnection('a', true, true),
        makeTlsConnection('b', true, false),
        makeTlsConnection('c', false, true)
      ];
      const retired: Map<string, NasConnection> = new Map<string, NasConnection>();
      expect(isSelfSignedTlsFor('a', connections, retired)).assertTrue();
      expect(isSelfSignedTlsFor('b', connections, retired)).assertFalse();
      expect(isSelfSignedTlsFor('c', connections, retired)).assertFalse();

      const retiredGone: Map<string, NasConnection> = new Map<string, NasConnection>();
      retiredGone.set('gone', makeTlsConnection('gone', true, true));
      expect(isSelfSignedTlsFor('gone', [], retiredGone)).assertTrue();
      expect(isSelfSignedTlsFor('missing', [makeTlsConnection('a', true, true)], retired)).assertFalse();

      const saved: NasConnection = makeTlsConnection('a', true, false);
      const retiredConflict: Map<string, NasConnection> = new Map<string, NasConnection>();
      retiredConflict.set('a', makeTlsConnection('a', true, true));
      expect(isSelfSignedTlsFor('a', [saved], retiredConflict)).assertFalse();
    });

    it('saved_connection_lookup', 0, () => {
      const saved: NasConnection = makeTlsConnection('a', true, false);
      const retired: Map<string, NasConnection> = new Map<string, NasConnection>();
      retired.set('a', makeTlsConnection('a', true, true));
      expect(findSavedNasConnection('a', [saved]) === saved).assertTrue();
      expect(findSavedNasConnection('gone', []) === undefined).assertTrue();
      expect(findSavedNasConnection('', [makeTlsConnection('a', false, false)]) === undefined).assertTrue();
    });
  });
}
