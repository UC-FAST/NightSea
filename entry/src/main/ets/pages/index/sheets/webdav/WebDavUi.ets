import { WebDavErrorKind } from '../../../../model/WebDavConnection';

/** 协议错误统一映射为可读文案；未知错误回退为通用连接失败。 */
export function webDavErrorText(kind: WebDavErrorKind | undefined): Resource {
  if (kind === WebDavErrorKind.AUTH) {
    return $r('app.string.webdav_auth_failed');
  }
  if (kind === WebDavErrorKind.NOT_FOUND) {
    return $r('app.string.webdav_not_found');
  }
  if (kind === WebDavErrorKind.UNSUPPORTED) {
    return $r('app.string.webdav_unsupported');
  }
  if (kind === WebDavErrorKind.TIMEOUT) {
    return $r('app.string.webdav_timeout');
  }
  if (kind === WebDavErrorKind.DNS) {
    return $r('app.string.webdav_dns_failed');
  }
  if (kind === WebDavErrorKind.TLS) {
    return $r('app.string.webdav_tls_failed');
  }
  if (kind === WebDavErrorKind.CLEARTEXT) {
    return $r('app.string.webdav_cleartext_blocked');
  }
  if (kind === WebDavErrorKind.IO) {
    return $r('app.string.webdav_io_failed');
  }
  if (kind === WebDavErrorKind.PROTOCOL) {
    return $r('app.string.webdav_protocol_failed');
  }
  if (kind === WebDavErrorKind.CANCELLED) {
    return $r('app.string.webdav_cancel_download');
  }
  return $r('app.string.webdav_connect_failed');
}
