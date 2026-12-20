import { I18n } from '../../common/I18n';
import { NasErrorKind } from '../../model/NasConnection';

/** 将 HTTP 状态码映射为 WebDAV 错误分类（PROPFIND/下载/上传共用）。 */
export function nasErrorKindForHttpStatus(status: number): NasErrorKind {
  if (status === 401 || status === 403) {
    return NasErrorKind.AUTH;
  }
  if (status === 404) {
    return NasErrorKind.NOT_FOUND;
  }
  if (status === 405 || status === 501) {
    return NasErrorKind.UNSUPPORTED;
  }
  return NasErrorKind.PROTOCOL;
}

function nasErrorKindForRcpCode(code: number): NasErrorKind {
  if (code === 1007900992 || code === 1007900993) {
    return NasErrorKind.CANCELLED;
  }
  if (code === 1007900006) {
    return NasErrorKind.DNS;
  }
  if (code === 1007900028) {
    return NasErrorKind.TIMEOUT;
  }
  if (code === 1007900035 || code === 1007900058 || code === 1007900059 || code === 1007900060 ||
    code === 1007900077 || code === 1007900090 || code === 1007900097) {
    return NasErrorKind.TLS;
  }
  if (code === 1007900094) {
    return NasErrorKind.AUTH;
  }
  if (code === 1007900078) {
    return NasErrorKind.NOT_FOUND;
  }
  if (code === 1007900001 || code === 1007900998) {
    return NasErrorKind.UNSUPPORTED;
  }
  if (code === 1007900201) {
    return NasErrorKind.CLEARTEXT;
  }
  if (code === 1007900003 || code === 1007900008 || code === 1007900016 || code === 1007900018 ||
    code === 1007900052 || code === 1007900061 || code === 1007900092 || code === 1007900991) {
    return NasErrorKind.PROTOCOL;
  }
  if (code === 1007900055 || code === 1007900056) {
    return NasErrorKind.NETWORK;
  }
  return NasErrorKind.NETWORK;
}

/** 将 HarmonyOS 网络错误码（http/socket 2300xxx 与 RCP 1007900xxx）映射为 WebDAV 可展示的错误分类。 */
export function nasErrorKindForCode(code: number): NasErrorKind {
  if (code >= 1007900000 && code < 1007910000) {
    return nasErrorKindForRcpCode(code);
  }
  if (code === 2300005 || code === 2300006) {
    return NasErrorKind.DNS;
  }
  if (code === 2300028) {
    return NasErrorKind.TIMEOUT;
  }
  if (code === 2300058 || code === 2300059 || code === 2300060 || code === 2300077) {
    return NasErrorKind.TLS;
  }
  if (code === 2300997) {
    return NasErrorKind.CLEARTEXT;
  }
  if (code === 2300094) {
    return NasErrorKind.AUTH;
  }
  if (code === 2300078) {
    return NasErrorKind.NOT_FOUND;
  }
  if (code === 2300001) {
    return NasErrorKind.UNSUPPORTED;
  }
  if (code === 2300003 || code === 2300008) {
    return NasErrorKind.PROTOCOL;
  }
  return NasErrorKind.NETWORK;
}

/** 将错误分类映射为 UI 与 Toast 共用的文案 key。 */
export function nasErrorToastKey(kind: NasErrorKind | undefined): string {
  if (kind === NasErrorKind.AUTH) {
    return 'webdav_auth_failed';
  }
  if (kind === NasErrorKind.NOT_FOUND) {
    return 'webdav_not_found';
  }
  if (kind === NasErrorKind.UNSUPPORTED) {
    return 'webdav_unsupported';
  }
  if (kind === NasErrorKind.TIMEOUT) {
    return 'webdav_timeout';
  }
  if (kind === NasErrorKind.DNS) {
    return 'webdav_dns_failed';
  }
  if (kind === NasErrorKind.TLS) {
    return 'webdav_tls_failed';
  }
  if (kind === NasErrorKind.CLEARTEXT) {
    return 'webdav_cleartext_blocked';
  }
  if (kind === NasErrorKind.IO) {
    return 'webdav_io_failed';
  }
  if (kind === NasErrorKind.PROTOCOL) {
    return 'webdav_protocol_failed';
  }
  if (kind === NasErrorKind.CANCELLED) {
    return 'webdav_cancel_download';
  }
  if (kind === NasErrorKind.SMB_UNSUPPORTED) {
    return 'smb_unsupported';
  }
  if (kind === NasErrorKind.SMB_RUNTIME_UNSUPPORTED) {
    return 'smb_runtime_unsupported';
  }
  return 'webdav_connect_failed';
}

/** 错误提示中的连接标识：优先连接名称，缺失时回退主机地址。 */
export function nasConnectionContextName(name: string, host: string): string {
  const trimmedName: string = name.trim();
  if (trimmedName.length > 0) {
    return trimmedName;
  }
  return host.trim();
}

/** 从协议错误详情中提取 HTTP 状态码标签（如 http 500 -> HTTP 500）；其他详情返回空串。 */
export function nasHttpStatusLabel(detail: string): string {
  let statusText: string = detail.trim();
  const lower: string = statusText.toLowerCase();
  if (lower.startsWith('move http ')) {
    statusText = statusText.substring(10).trim();
  } else if (lower.startsWith('http ')) {
    statusText = statusText.substring(5).trim();
  } else {
    return '';
  }
  if (statusText.length !== 3) {
    return '';
  }
  for (let i = 0; i < 3; i++) {
    const code: number = statusText.charCodeAt(i);
    if (code < 48 || code > 57) {
      return '';
    }
  }
  const status: number = Number(statusText);
  return status >= 100 && status <= 599 ? `HTTP ${status}` : '';
}

/** 带连接名称的错误标题；连接名为空时退化为基础文案。 */
export function nasErrorMessage(kind: NasErrorKind | undefined, connectionName: string): string {
  const base: string = I18n.t(nasErrorToastKey(kind));
  const name: string = connectionName.trim();
  return name.length > 0 ? I18n.t('webdav_error_named', name, base) : base;
}

/** Toast 专用文案：带连接名称，协议错误含 HTTP 状态时追加括号说明。 */
export function nasErrorToastMessage(kind: NasErrorKind | undefined, connectionName: string,
  detail: string): string {
  const message: string = nasErrorMessage(kind, connectionName);
  if (kind !== NasErrorKind.PROTOCOL) {
    return message;
  }
  const status: string = nasHttpStatusLabel(detail);
  return status.length > 0 ? I18n.t('webdav_error_with_detail', message, status) : message;
}
