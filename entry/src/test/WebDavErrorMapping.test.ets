import { describe, expect, it } from '@ohos/hypium';
import { WebDavErrorKind } from '../main/ets/model/WebDavConnection';
import {
  webDavErrorKindForCode,
  webDavErrorKindForHttpStatus
} from '../main/ets/service/webdav/WebDavErrorMapping';

export default function webDavErrorMappingTest() {
  describe('webdav_error_mapping', () => {
    it('maps_error_codes_to_kinds', 0, () => {
      const codes: number[] = [
        2300005, 2300006, 2300028, 2300058, 2300059, 2300060, 2300077, 2300997,
        2300094, 2300078, 999999
      ];
      const kinds: WebDavErrorKind[] = [
        WebDavErrorKind.DNS, WebDavErrorKind.DNS, WebDavErrorKind.TIMEOUT,
        WebDavErrorKind.TLS, WebDavErrorKind.TLS, WebDavErrorKind.TLS, WebDavErrorKind.TLS,
        WebDavErrorKind.CLEARTEXT, WebDavErrorKind.AUTH, WebDavErrorKind.NOT_FOUND,
        WebDavErrorKind.NETWORK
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
  });
}
