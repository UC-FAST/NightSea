import { describe, expect, it } from '@ohos/hypium';
import { NasErrorKind } from '../main/ets/model/NasConnection';
import {
  nasConnectionContextName,
  nasErrorKindForCode,
  nasErrorKindForHttpStatus,
  nasErrorToastKey,
  nasHttpStatusLabel
} from '../main/ets/service/nas/NasErrorMapping';

export default function nasErrorMappingTest() {
  describe('nas_error_mapping', () => {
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
      const kinds: NasErrorKind[] = [
        NasErrorKind.DNS, NasErrorKind.DNS, NasErrorKind.TIMEOUT,
        NasErrorKind.TLS, NasErrorKind.TLS, NasErrorKind.TLS, NasErrorKind.TLS,
        NasErrorKind.CLEARTEXT, NasErrorKind.AUTH, NasErrorKind.NOT_FOUND,
        NasErrorKind.UNSUPPORTED, NasErrorKind.PROTOCOL, NasErrorKind.PROTOCOL,
        NasErrorKind.NETWORK,
        NasErrorKind.CANCELLED, NasErrorKind.CANCELLED, NasErrorKind.DNS,
        NasErrorKind.TIMEOUT, NasErrorKind.TLS, NasErrorKind.TLS,
        NasErrorKind.TLS, NasErrorKind.TLS, NasErrorKind.TLS,
        NasErrorKind.TLS, NasErrorKind.TLS, NasErrorKind.AUTH,
        NasErrorKind.NOT_FOUND, NasErrorKind.UNSUPPORTED, NasErrorKind.UNSUPPORTED,
        NasErrorKind.CLEARTEXT, NasErrorKind.PROTOCOL, NasErrorKind.PROTOCOL,
        NasErrorKind.PROTOCOL, NasErrorKind.PROTOCOL, NasErrorKind.PROTOCOL,
        NasErrorKind.NETWORK, NasErrorKind.NETWORK, NasErrorKind.PROTOCOL,
        NasErrorKind.PROTOCOL, NasErrorKind.PROTOCOL, NasErrorKind.NETWORK
      ];
      for (let i = 0; i < codes.length; i++) {
        expect(nasErrorKindForCode(codes[i])).assertEqual(kinds[i]);
      }
    });

    it('maps_http_status_to_error_kind', 0, () => {
      const statuses: number[] = [401, 403, 404, 405, 501, 500];
      const kinds: NasErrorKind[] = [
        NasErrorKind.AUTH, NasErrorKind.AUTH, NasErrorKind.NOT_FOUND,
        NasErrorKind.UNSUPPORTED, NasErrorKind.UNSUPPORTED, NasErrorKind.PROTOCOL
      ];
      for (let i = 0; i < statuses.length; i++) {
        expect(nasErrorKindForHttpStatus(statuses[i])).assertEqual(kinds[i]);
      }
    });

    it('maps_error_kinds_to_toast_keys', 0, () => {
      expect(nasErrorToastKey(NasErrorKind.AUTH)).assertEqual('webdav_auth_failed');
      expect(nasErrorToastKey(NasErrorKind.PROTOCOL)).assertEqual('webdav_protocol_failed');
      expect(nasErrorToastKey(NasErrorKind.CANCELLED)).assertEqual('webdav_cancel_download');
      expect(nasErrorToastKey(NasErrorKind.DNS)).assertEqual('webdav_dns_failed');
      expect(nasErrorToastKey(NasErrorKind.UNSUPPORTED)).assertEqual('webdav_unsupported');
      expect(nasErrorToastKey(NasErrorKind.SMB_UNSUPPORTED)).assertEqual('smb_unsupported');
      expect(nasErrorToastKey(NasErrorKind.SMB_RUNTIME_UNSUPPORTED))
        .assertEqual('smb_runtime_unsupported');
      expect(nasErrorToastKey(undefined)).assertEqual('webdav_connect_failed');
    });

    it('prefers_connection_name_then_host', 0, () => {
      expect(nasConnectionContextName('  家庭 NAS ', '192.168.1.2')).assertEqual('家庭 NAS');
      expect(nasConnectionContextName('', ' 192.168.1.2 ')).assertEqual('192.168.1.2');
      expect(nasConnectionContextName('   ', '')).assertEqual('');
    });

    it('extracts_http_status_label_from_protocol_detail', 0, () => {
      expect(nasHttpStatusLabel('http 500')).assertEqual('HTTP 500');
      expect(nasHttpStatusLabel('move http 409')).assertEqual('HTTP 409');
      expect(nasHttpStatusLabel('HTTP 503')).assertEqual('HTTP 503');
      expect(nasHttpStatusLabel('non-text propfind response')).assertEqual('');
      expect(nasHttpStatusLabel('http 99')).assertEqual('');
      expect(nasHttpStatusLabel('http 600')).assertEqual('');
      expect(nasHttpStatusLabel('http abc')).assertEqual('');
      expect(nasHttpStatusLabel('')).assertEqual('');
    });
  });
}
