import { describe, expect, it } from '@ohos/hypium';
import { WebDavErrorKind } from '../main/ets/model/WebDavConnection';
import {
  webDavErrorKindForCode,
  webDavErrorKindForHttpStatus
} from '../main/ets/service/webdav/WebDavErrorMapping';

export default function webDavErrorMappingTest() {
  describe('webdav_error_mapping', () => {
    it('maps_dns_errors', 0, () => {
      expect(webDavErrorKindForCode(2300005)).assertEqual(WebDavErrorKind.DNS);
      expect(webDavErrorKindForCode(2300006)).assertEqual(WebDavErrorKind.DNS);
    });

    it('maps_timeout', 0, () => {
      expect(webDavErrorKindForCode(2300028)).assertEqual(WebDavErrorKind.TIMEOUT);
    });

    it('maps_tls_errors_without_auth_side_effect', 0, () => {
      expect(webDavErrorKindForCode(2300058)).assertEqual(WebDavErrorKind.TLS);
      expect(webDavErrorKindForCode(2300059)).assertEqual(WebDavErrorKind.TLS);
      expect(webDavErrorKindForCode(2300060)).assertEqual(WebDavErrorKind.TLS);
      expect(webDavErrorKindForCode(2300077)).assertEqual(WebDavErrorKind.TLS);
    });

    it('maps_cleartext_block', 0, () => {
      expect(webDavErrorKindForCode(2300997)).assertEqual(WebDavErrorKind.CLEARTEXT);
    });

    it('maps_auth_and_not_found', 0, () => {
      expect(webDavErrorKindForCode(2300094)).assertEqual(WebDavErrorKind.AUTH);
      expect(webDavErrorKindForCode(2300078)).assertEqual(WebDavErrorKind.NOT_FOUND);
    });

    it('falls_back_to_network', 0, () => {
      expect(webDavErrorKindForCode(999999)).assertEqual(WebDavErrorKind.NETWORK);
    });

    it('maps_http_status_to_error_kind', 0, () => {
      expect(webDavErrorKindForHttpStatus(401)).assertEqual(WebDavErrorKind.AUTH);
      expect(webDavErrorKindForHttpStatus(403)).assertEqual(WebDavErrorKind.AUTH);
      expect(webDavErrorKindForHttpStatus(404)).assertEqual(WebDavErrorKind.NOT_FOUND);
      expect(webDavErrorKindForHttpStatus(405)).assertEqual(WebDavErrorKind.UNSUPPORTED);
      expect(webDavErrorKindForHttpStatus(501)).assertEqual(WebDavErrorKind.UNSUPPORTED);
      expect(webDavErrorKindForHttpStatus(500)).assertEqual(WebDavErrorKind.PROTOCOL);
    });
  });
}
