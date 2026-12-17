import { describe, expect, it } from '@ohos/hypium';
import { WebDavConnection } from '../main/ets/model/WebDavConnection';
import { findSavedWebDavConnection, isSelfSignedTlsFor } from '../main/ets/service/webdav/WebDavStreamRules';

function makeTlsConnection(id: string, useTls: boolean, allowSelfSigned: boolean): WebDavConnection {
  const connection: WebDavConnection = new WebDavConnection();
  connection.id = id;
  connection.name = id;
  connection.host = 'nas.local';
  connection.useTls = useTls;
  connection.allowSelfSigned = allowSelfSigned;
  return connection;
}

export default function webDavStreamRulesTest() {
  describe('webdav_stream_rules', () => {
    it('self_signed_tls_resolution', 0, () => {
      const connections: WebDavConnection[] = [
        makeTlsConnection('a', true, true),
        makeTlsConnection('b', true, false),
        makeTlsConnection('c', false, true)
      ];
      const retired: Map<string, WebDavConnection> = new Map<string, WebDavConnection>();
      expect(isSelfSignedTlsFor('a', connections, retired)).assertTrue();
      expect(isSelfSignedTlsFor('b', connections, retired)).assertFalse();
      expect(isSelfSignedTlsFor('c', connections, retired)).assertFalse();

      const retiredGone: Map<string, WebDavConnection> = new Map<string, WebDavConnection>();
      retiredGone.set('gone', makeTlsConnection('gone', true, true));
      expect(isSelfSignedTlsFor('gone', [], retiredGone)).assertTrue();
      expect(isSelfSignedTlsFor('missing', [makeTlsConnection('a', true, true)], retired)).assertFalse();

      const saved: WebDavConnection = makeTlsConnection('a', true, false);
      const retiredConflict: Map<string, WebDavConnection> = new Map<string, WebDavConnection>();
      retiredConflict.set('a', makeTlsConnection('a', true, true));
      expect(isSelfSignedTlsFor('a', [saved], retiredConflict)).assertFalse();
    });

    it('saved_connection_lookup', 0, () => {
      const saved: WebDavConnection = makeTlsConnection('a', true, false);
      const retired: Map<string, WebDavConnection> = new Map<string, WebDavConnection>();
      retired.set('a', makeTlsConnection('a', true, true));
      expect(findSavedWebDavConnection('a', [saved]) === saved).assertTrue();
      expect(findSavedWebDavConnection('gone', []) === undefined).assertTrue();
      expect(findSavedWebDavConnection('', [makeTlsConnection('a', false, false)]) === undefined).assertTrue();
    });
  });
}
