import { describe, expect, it } from '@ohos/hypium';
import { WebDavErrorKind } from '../main/ets/model/WebDavConnection';
import {
  webDavConnectionContextName,
  webDavErrorKindForCode,
  webDavErrorKindForHttpStatus,
  webDavErrorToastKey,
  webDavHttpStatusLabel
} from '../main/ets/service/webdav/WebDavErrorMapping';

export default function webDavErrorMappingTest() {
  describe('webdav_error_mapping', () => {
    it('maps_error_codes_to_kinds', 0, () => {
      const codes: number[] = [
        2300005, 2300006, 2300028, 2300058, 2300059, 2300060, 2300077, 2300997,
        2300094, 2300078, 2300001, 2300003, 2300008, 999999,
        1007900992, 1007900993, 1007900006, 1007900028, 1007900035, 1007900058,
        1007900059, 1007900060, 1007900077, 1007900090, 1007900097, 1007900094,
        1007900078, 1007900001, 1007900998, 1007900201, 1007900003, 1007900008,
        1007900016, 1007900018, 1007900052, 1007900055, 1007900056, 1007900061,
        1007900092, 1007900991, 1007900999
      ];
      const kinds: WebDavErrorKind[] = [
        WebDavErrorKind.DNS, WebDavErrorKind.DNS, WebDavErrorKind.TIMEOUT,
        WebDavErrorKind.TLS, WebDavErrorKind.TLS, WebDavErrorKind.TLS, WebDavErrorKind.TLS,
        WebDavErrorKind.CLEARTEXT, WebDavErrorKind.AUTH, WebDavErrorKind.NOT_FOUND,
        WebDavErrorKind.UNSUPPORTED, WebDavErrorKind.PROTOCOL, WebDavErrorKind.PROTOCOL,
        WebDavErrorKind.NETWORK,
        WebDavErrorKind.CANCELLED, WebDavErrorKind.CANCELLED, WebDavErrorKind.DNS,
        WebDavErrorKind.TIMEOUT, WebDavErrorKind.TLS, WebDavErrorKind.TLS,
        WebDavErrorKind.TLS, WebDavErrorKind.TLS, WebDavErrorKind.TLS,
        WebDavErrorKind.TLS, WebDavErrorKind.TLS, WebDavErrorKind.AUTH,
        WebDavErrorKind.NOT_FOUND, WebDavErrorKind.UNSUPPORTED, WebDavErrorKind.UNSUPPORTED,
        WebDavErrorKind.CLEARTEXT, WebDavErrorKind.PROTOCOL, WebDavErrorKind.PROTOCOL,
        WebDavErrorKind.PROTOCOL, WebDavErrorKind.PROTOCOL, WebDavErrorKind.PROTOCOL,
        WebDavErrorKind.NETWORK, WebDavErrorKind.NETWORK, WebDavErrorKind.PROTOCOL,
        WebDavErrorKind.PROTOCOL, WebDavErrorKind.PROTOCOL, WebDavErrorKind.NETWORK
      ];
      for (let i = 0; i < codes.length; i++) {
        expect(webDavErrorKindForCode(codes[i])).assertEqual(kinds[i]);
      }
    });

    it('maps_http_status_to_error_kind', 0, () => {
      const statuses: number[] = [401, 403, 404, 405, 501, 500];
      const kinds: WebDavErrorKind[] = [
        WebDavErrorKind.AUTH, WebDavErrorKind.AUTH, WebDavErrorKind.NOT_FOUND,
        WebDavErrorKind.UNSUPPORTED, WebDavErrorKind.UNSUPPORTED, WebDavErrorKind.PROTOCOL
      ];
      for (let i = 0; i < statuses.length; i++) {
        expect(webDavErrorKindForHttpStatus(statuses[i])).assertEqual(kinds[i]);
      }
    });

    it('maps_error_kinds_to_toast_keys', 0, () => {
      expect(webDavErrorToastKey(WebDavErrorKind.AUTH)).assertEqual('webdav_auth_failed');
      expect(webDavErrorToastKey(WebDavErrorKind.PROTOCOL)).assertEqual('webdav_protocol_failed');
      expect(webDavErrorToastKey(WebDavErrorKind.CANCELLED)).assertEqual('webdav_cancel_download');
      expect(webDavErrorToastKey(WebDavErrorKind.DNS)).assertEqual('webdav_dns_failed');
      expect(webDavErrorToastKey(WebDavErrorKind.UNSUPPORTED)).assertEqual('webdav_unsupported');
      expect(webDavErrorToastKey(undefined)).assertEqual('webdav_connect_failed');
    });

    it('prefers_connection_name_then_host', 0, () => {
      expect(webDavConnectionContextName('  家庭 NAS ', '192.168.1.2')).assertEqual('家庭 NAS');
      expect(webDavConnectionContextName('', ' 192.168.1.2 ')).assertEqual('192.168.1.2');
      expect(webDavConnectionContextName('   ', '')).assertEqual('');
    });

    it('extracts_http_status_label_from_protocol_detail', 0, () => {
      expect(webDavHttpStatusLabel('http 500')).assertEqual('HTTP 500');
      expect(webDavHttpStatusLabel('move http 409')).assertEqual('HTTP 409');
      expect(webDavHttpStatusLabel('HTTP 503')).assertEqual('HTTP 503');
      expect(webDavHttpStatusLabel('non-text propfind response')).assertEqual('');
      expect(webDavHttpStatusLabel('http 99')).assertEqual('');
      expect(webDavHttpStatusLabel('http 600')).assertEqual('');
      expect(webDavHttpStatusLabel('http abc')).assertEqual('');
      expect(webDavHttpStatusLabel('')).assertEqual('');
    });
  });
}
