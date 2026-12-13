import { WebDavErrorKind } from '../../model/WebDavConnection';

/** 将 HarmonyOS 网络错误码映射为 WebDAV 可展示的错误分类。 */
export function webDavErrorKindForCode(code: number): WebDavErrorKind {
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
