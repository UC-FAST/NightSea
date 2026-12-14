import { describe, expect, it } from '@ohos/hypium';
import { WebDavConnection } from '../main/ets/model/WebDavConnection';
import {
  connectionRowValues, sameConnectionContent
} from '../main/ets/service/webdav/WebDavConnectionSync';

function makeConnection(id: string): WebDavConnection {
  const connection: WebDavConnection = new WebDavConnection();
  connection.id = id;
  connection.name = 'NAS';
  connection.protocol = 'webdav';
  connection.host = 'nas.local';
  connection.port = 8080;
  connection.rootPath = '/music';
  connection.username = 'music';
  connection.useTls = true;
  connection.allowSelfSigned = true;
  connection.hasPassword = true;
  connection.protocolConfig = '{"v":1,"domain":"WORKGROUP"}';
  return connection;
}

export default function webDavConnectionSyncTest() {
  describe('webdav_connection_sync', () => {
    it('serializes_protocol_password_flag_and_port', 0, () => {
      const connection: WebDavConnection = makeConnection('connection-1');
      const values: string = JSON.stringify(connectionRowValues(connection, 123));
      expect(values.indexOf('"id":"connection-1"') >= 0).assertTrue();
      expect(values.indexOf('"protocol":"webdav"') >= 0).assertTrue();
      expect(values.indexOf('"rootPath":"/music"') >= 0).assertTrue();
      expect(values.indexOf('"port":8080') >= 0).assertTrue();
      expect(values.indexOf('"useTls":1') >= 0).assertTrue();
      expect(values.indexOf('"allowSelfSigned":1') >= 0).assertTrue();
      expect(values.indexOf('"hasPassword":1') >= 0).assertTrue();
      expect(values.indexOf('"updatedAt":123') >= 0).assertTrue();
      expect(values.indexOf('"protocolConfig":"{\\"v\\":1,\\"domain\\":\\"WORKGROUP\\"}"') >= 0)
        .assertTrue();
    });

    it('does_not_upload_password_field', 0, () => {
      const connection: WebDavConnection = makeConnection('connection-1');
      const values: string = JSON.stringify(connectionRowValues(connection, 123));
      // password 列仅为云端预留；连接行必须保持 NULL，不携带任何密码字段。
      expect(values.indexOf('"password"')).assertEqual(-1);
      expect(values.indexOf('"hasPassword":1') >= 0).assertTrue();
    });

    it('detects_changed_connection_content', 0, () => {
      const left: WebDavConnection = makeConnection('connection-1');
      const right: WebDavConnection = makeConnection('connection-1');
      expect(sameConnectionContent(left, right)).assertTrue();
      right.name = 'Renamed';
      expect(sameConnectionContent(left, right)).assertFalse();
      right.name = 'NAS';
      right.host = 'other.local';
      expect(sameConnectionContent(left, right)).assertFalse();
      right.host = 'nas.local';
      right.rootPath = '/other';
      expect(sameConnectionContent(left, right)).assertFalse();
      right.rootPath = '/music';
      right.protocol = 'smb';
      expect(sameConnectionContent(left, right)).assertFalse();
      right.protocol = 'webdav';
      right.hasPassword = false;
      expect(sameConnectionContent(left, right)).assertFalse();
      right.hasPassword = true;
      right.protocolConfig = '{"v":1,"domain":"OTHER"}';
      expect(sameConnectionContent(left, right)).assertFalse();
    });

    it('ignores_id_only_change', 0, () => {
      const left: WebDavConnection = makeConnection('connection-1');
      const right: WebDavConnection = makeConnection('connection-2');
      expect(sameConnectionContent(left, right)).assertTrue();
    });
  });
}
