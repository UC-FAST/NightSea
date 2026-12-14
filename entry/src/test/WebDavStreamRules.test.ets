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
    it('self_signed_requires_tls_and_flag', 0, () => {
      const connections: WebDavConnection[] = [
        makeTlsConnection('a', true, true),
        makeTlsConnection('b', true, false),
        makeTlsConnection('c', false, true)
      ];
      const retired: Map<string, WebDavConnection> = new Map<string, WebDavConnection>();
      expect(isSelfSignedTlsFor('a', connections, retired)).assertTrue();
      expect(isSelfSignedTlsFor('b', connections, retired)).assertFalse();
      expect(isSelfSignedTlsFor('c', connections, retired)).assertFalse();
    });

    it('self_signed_falls_back_to_retired_connections', 0, () => {
      const retired: Map<string, WebDavConnection> = new Map<string, WebDavConnection>();
      retired.set('gone', makeTlsConnection('gone', true, true));
      expect(isSelfSignedTlsFor('gone', [], retired)).assertTrue();
    });

    it('self_signed_unknown_connection_is_false', 0, () => {
      const retired: Map<string, WebDavConnection> = new Map<string, WebDavConnection>();
      expect(isSelfSignedTlsFor('missing', [makeTlsConnection('a', true, true)], retired)).assertFalse();
    });

    it('saved_connection_prefers_saved_list', 0, () => {
      const saved: WebDavConnection = makeTlsConnection('a', true, false);
      const retired: Map<string, WebDavConnection> = new Map<string, WebDavConnection>();
      retired.set('a', makeTlsConnection('a', true, true));
      expect(isSelfSignedTlsFor('a', [saved], retired)).assertFalse();
      expect(findSavedWebDavConnection('a', [saved]) === saved).assertTrue();
    });

    it('saved_connection_ignores_retired', 0, () => {
      expect(findSavedWebDavConnection('gone', []) === undefined).assertTrue();
      expect(findSavedWebDavConnection('', [makeTlsConnection('a', false, false)]) === undefined).assertTrue();
    });
  });
}
