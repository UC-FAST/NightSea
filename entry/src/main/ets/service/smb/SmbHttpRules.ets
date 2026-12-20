import { mimeFromAudioExtension } from '../../common/AudioFormats';

export const SMB_BRIDGE_PREFIX: string = '/smb/';
export const SMB_BRIDGE_TOKEN_TTL_MS: number = 30 * 60 * 1000;
export const SMB_BRIDGE_MAX_TOKENS: number = 64;
const SMB_BRIDGE_TOKEN_MAX_LENGTH: number = 64;

export class SmbBridgeRoute {
  token: string = '';
}

function isSmbBridgeTokenChar(code: number): boolean {
  if (code >= 48 && code <= 57) {
    return true;
  }
  if (code >= 65 && code <= 90) {
    return true;
  }
  if (code >= 97 && code <= 122) {
    return true;
  }
  return code === 45;
}

function isValidSmbBridgeToken(token: string): boolean {
  if (token.length === 0 || token.length > SMB_BRIDGE_TOKEN_MAX_LENGTH) {
    return false;
  }
  for (let i = 0; i < token.length; i++) {
    if (!isSmbBridgeTokenChar(token.charCodeAt(i))) {
      return false;
    }
  }
  return true;
}

export function parseSmbBridgeRoute(target: string): SmbBridgeRoute | undefined {
  let path: string = target.trim();
  if (path.length === 0) {
    return undefined;
  }
  const queryIndex: number = path.indexOf('?');
  if (queryIndex >= 0) {
    path = path.substring(0, queryIndex);
  }
  const fragmentIndex: number = path.indexOf('#');
  if (fragmentIndex >= 0) {
    path = path.substring(0, fragmentIndex);
  }
  if (!path.startsWith(SMB_BRIDGE_PREFIX)) {
    return undefined;
  }
  const rest: string = path.substring(SMB_BRIDGE_PREFIX.length);
  if (rest.length === 0) {
    return undefined;
  }
  const slash: number = rest.indexOf('/');
  const token: string = slash >= 0 ? rest.substring(0, slash) : rest;
  if (!isValidSmbBridgeToken(token)) {
    return undefined;
  }
  const route: SmbBridgeRoute = new SmbBridgeRoute();
  route.token = token;
  return route;
}

export function extractSmbBridgeTokenFromUrl(url: string): string {
  const index: number = url.indexOf(SMB_BRIDGE_PREFIX);
  if (index < 0) {
    return '';
  }
  const route: SmbBridgeRoute | undefined = parseSmbBridgeRoute(url.substring(index));
  return route !== undefined ? route.token : '';
}

export function buildSmbBridgeUrl(baseUrl: string, token: string, remotePath: string): string {
  let base: string = baseUrl.trim();
  while (base.endsWith('/')) {
    base = base.substring(0, base.length - 1);
  }
  let path: string = remotePath.trim();
  const queryIndex: number = path.indexOf('?');
  if (queryIndex >= 0) {
    path = path.substring(0, queryIndex);
  }
  const slash: number = path.lastIndexOf('/');
  let basename: string = slash >= 0 ? path.substring(slash + 1) : path;
  if (basename.length === 0 || basename === '.' || basename === '..') {
    basename = 'stream';
  }
  return `${base}${SMB_BRIDGE_PREFIX}${token}/${encodeURIComponent(basename)}`;
}

export function smbHttpContentType(remotePath: string): string {
  const mime: string = mimeFromAudioExtension(remotePath);
  return mime.length > 0 ? mime : 'application/octet-stream';
}
