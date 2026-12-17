import { WebDavErrorKind } from '../../model/WebDavConnection';

/** 将 HTTP 状态码映射为 WebDAV 错误分类（PROPFIND/下载/上传共用）。 */
export function webDavErrorKindForHttpStatus(status: number): WebDavErrorKind {
  if (status === 401 || status === 403) {
    return WebDavErrorKind.AUTH;
  }
  if (status === 404) {
    return WebDavErrorKind.NOT_FOUND;
  }
  if (status === 405 || status === 501) {
    return WebDavErrorKind.UNSUPPORTED;
  }
  return WebDavErrorKind.PROTOCOL;
}

function webDavErrorKindForRcpCode(code: number): WebDavErrorKind {
  if (code === 1007900992 || code === 1007900993) {
    return WebDavErrorKind.CANCELLED;
  }
  if (code === 1007900006) {
    return WebDavErrorKind.DNS;
  }
  if (code === 1007900028) {
    return WebDavErrorKind.TIMEOUT;
  }
  if (code === 1007900035 || code === 1007900058 || code === 1007900059 || code === 1007900060 ||
    code === 1007900077 || code === 1007900090 || code === 1007900097) {
    return WebDavErrorKind.TLS;
  }
  if (code === 1007900094) {
    return WebDavErrorKind.AUTH;
  }
  if (code === 1007900078) {
    return WebDavErrorKind.NOT_FOUND;
  }
  if (code === 1007900001 || code === 1007900998) {
    return WebDavErrorKind.UNSUPPORTED;
  }
  if (code === 1007900201) {
    return WebDavErrorKind.CLEARTEXT;
  }
  if (code === 1007900003 || code === 1007900008 || code === 1007900016 || code === 1007900018 ||
    code === 1007900052 || code === 1007900061 || code === 1007900092 || code === 1007900991) {
    return WebDavErrorKind.PROTOCOL;
  }
  if (code === 1007900055 || code === 1007900056) {
    return WebDavErrorKind.NETWORK;
  }
  return WebDavErrorKind.NETWORK;
}

/** 将 HarmonyOS 网络错误码（http/socket 2300xxx 与 RCP 1007900xxx）映射为 WebDAV 可展示的错误分类。 */
export function webDavErrorKindForCode(code: number): WebDavErrorKind {
  if (code >= 1007900000 && code < 1007910000) {
    return webDavErrorKindForRcpCode(code);
  }
  if (code === 2300005 || code === 2300006) {
    return WebDavErrorKind.DNS;
  }
  if (code === 2300028) {
    return WebDavErrorKind.TIMEOUT;
  }
  if (code === 2300058 || code === 2300059 || code === 2300060 || code === 2300077) {
    return WebDavErrorKind.TLS;
  }
  if (code === 2300997) {
    return WebDavErrorKind.CLEARTEXT;
  }
  if (code === 2300094) {
    return WebDavErrorKind.AUTH;
  }
  if (code === 2300078) {
    return WebDavErrorKind.NOT_FOUND;
  }
  if (code === 2300001) {
    return WebDavErrorKind.UNSUPPORTED;
  }
  if (code === 2300003 || code === 2300008) {
    return WebDavErrorKind.PROTOCOL;
  }
  return WebDavErrorKind.NETWORK;
}

/** 将错误分类映射为既有 Toast 文案 key（与 WebDavUi.webDavErrorText 保持一致）。 */
export function webDavErrorToastKey(kind: WebDavErrorKind | undefined): string {
  if (kind === WebDavErrorKind.AUTH) {
    return 'webdav_auth_failed';
  }
  if (kind === WebDavErrorKind.NOT_FOUND) {
    return 'webdav_not_found';
  }
  if (kind === WebDavErrorKind.UNSUPPORTED) {
    return 'webdav_unsupported';
  }
  if (kind === WebDavErrorKind.TIMEOUT) {
    return 'webdav_timeout';
  }
  if (kind === WebDavErrorKind.DNS) {
    return 'webdav_dns_failed';
  }
  if (kind === WebDavErrorKind.TLS) {
    return 'webdav_tls_failed';
  }
  if (kind === WebDavErrorKind.CLEARTEXT) {
    return 'webdav_cleartext_blocked';
  }
  if (kind === WebDavErrorKind.IO) {
    return 'webdav_io_failed';
  }
  if (kind === WebDavErrorKind.PROTOCOL) {
    return 'webdav_protocol_failed';
  }
  if (kind === WebDavErrorKind.CANCELLED) {
    return 'webdav_cancel_download';
  }
  return 'webdav_connect_failed';
}
