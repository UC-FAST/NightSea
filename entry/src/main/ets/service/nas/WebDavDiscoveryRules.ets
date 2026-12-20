import { normalizeRemotePath } from '../../common/RemotePath';

export const WEBDAV_TCP_SERVICE_TYPE: string = '_webdav._tcp';
export const WEBDAV_TLS_TCP_SERVICE_TYPE: string = '_webdavs._tcp';
export const WEBDAV_DISCOVERY_SERVICE_TYPES: string[] = [
  WEBDAV_TCP_SERVICE_TYPE,
  WEBDAV_TLS_TCP_SERVICE_TYPE
];

const INSTANCE_KEY_SEPARATOR: string = '\u0000';
const DEFAULT_DISCOVERY_PATH: string = '/';

/** mDNS TXT 属性（已解码为字符串）；key 通常为 path 等短标识。 */
export class WebDavDiscoveryAttribute {
  key: string = '';
  value: string = '';
}

/** 归一化后的 mDNS 服务记录；不依赖 SDK 类型，便于单测。 */
export class WebDavDiscoveryRecord {
  serviceType: string = '';
  serviceName: string = '';
  host: string = '';
  port: number = 0;
  attributes: WebDavDiscoveryAttribute[] = [];
}

/** 供连接表单展示与回填的发现候选。 */
export class WebDavDiscoveryCandidate {
  instanceKey: string = '';
  serviceType: string = '';
  serviceName: string = '';
  name: string = '';
  host: string = '';
  port: number = 0;
  useTls: boolean = false;
  rootPath: string = '/';
}

/** 候选应用到表单时的字段结果。 */
export class WebDavDiscoveryPrefill {
  name: string = '';
  host: string = '';
  port: number = 0;
  useTls: boolean = false;
  rootPath: string = '/';
}

export function normalizeDiscoveryServiceType(type: string): string {
  const trimmed: string = type.trim().toLowerCase();
  let end: number = trimmed.length;
  while (end > 0 && trimmed.charAt(end - 1) === '.') {
    end--;
  }
  return trimmed.substring(0, end);
}

export function isSupportedWebDavServiceType(type: string): boolean {
  const normalized: string = normalizeDiscoveryServiceType(type);
  return normalized === WEBDAV_TCP_SERVICE_TYPE || normalized === WEBDAV_TLS_TCP_SERVICE_TYPE;
}

export function serviceTypeUsesTls(type: string): boolean {
  return normalizeDiscoveryServiceType(type) === WEBDAV_TLS_TCP_SERVICE_TYPE;
}

export function discoveryInstanceKey(serviceType: string, serviceName: string): string {
  return `${normalizeDiscoveryServiceType(serviceType)}${INSTANCE_KEY_SEPARATOR}${serviceName.trim()}`;
}

function isValidDiscoveryPort(port: number): boolean {
  return Number.isFinite(port) && port > 0 && port <= 65535;
}

function isValidDiscoveryHost(host: string): boolean {
  return host.length > 0 && host.indexOf(' ') < 0;
}

/** 取 TXT 中的 path 属性作为连接根路径；缺失或非法时回退 /。 */
export function pickDiscoveryTxtPath(attributes: WebDavDiscoveryAttribute[]): string {
  let result: string = DEFAULT_DISCOVERY_PATH;
  for (let i = 0; i < attributes.length; i++) {
    const attribute: WebDavDiscoveryAttribute = attributes[i];
    if (attribute.key.trim().toLowerCase() !== 'path') {
      continue;
    }
    const raw: string = attribute.value.trim();
    if (raw.length > 0) {
      const withSlash: string = raw.startsWith('/') ? raw : `/${raw}`;
      result = normalizeRemotePath(withSlash);
      break;
    }
  }
  return result;
}

export function buildDiscoveryCandidate(record: WebDavDiscoveryRecord): WebDavDiscoveryCandidate | undefined {
  const serviceType: string = normalizeDiscoveryServiceType(record.serviceType);
  if (!isSupportedWebDavServiceType(serviceType)) {
    return undefined;
  }
  const host: string = record.host.trim();
  if (!isValidDiscoveryHost(host)) {
    return undefined;
  }
  const port: number = Math.floor(record.port);
  if (!isValidDiscoveryPort(port)) {
    return undefined;
  }
  const serviceName: string = record.serviceName.trim();
  const candidate: WebDavDiscoveryCandidate = new WebDavDiscoveryCandidate();
  candidate.instanceKey = discoveryInstanceKey(serviceType, serviceName);
  candidate.serviceType = serviceType;
  candidate.serviceName = serviceName;
  candidate.name = serviceName.length > 0 ? serviceName : host;
  candidate.host = host;
  candidate.port = port;
  candidate.useTls = serviceTypeUsesTls(serviceType);
  candidate.rootPath = pickDiscoveryTxtPath(record.attributes);
  return candidate;
}

function compareDiscoveryCandidates(left: WebDavDiscoveryCandidate, right: WebDavDiscoveryCandidate): number {
  const byName: number = left.name.localeCompare(right.name);
  if (byName !== 0) {
    return byName;
  }
  const byHost: number = left.host.localeCompare(right.host);
  if (byHost !== 0) {
    return byHost;
  }
  if (left.port !== right.port) {
    return left.port - right.port;
  }
  return left.instanceKey.localeCompare(right.instanceKey);
}

/** 按 instanceKey 去重后返回排序新数组；不修改入参。 */
export function mergeDiscoveryCandidate(list: WebDavDiscoveryCandidate[],
  next: WebDavDiscoveryCandidate): WebDavDiscoveryCandidate[] {
  const merged: WebDavDiscoveryCandidate[] = [];
  let replaced: boolean = false;
  for (let i = 0; i < list.length; i++) {
    if (list[i].instanceKey === next.instanceKey) {
      merged.push(next);
      replaced = true;
    } else {
      merged.push(list[i]);
    }
  }
  if (!replaced) {
    merged.push(next);
  }
  merged.sort(compareDiscoveryCandidates);
  return merged;
}

export function removeDiscoveryCandidate(list: WebDavDiscoveryCandidate[],
  instanceKey: string): WebDavDiscoveryCandidate[] {
  const next: WebDavDiscoveryCandidate[] = [];
  for (let i = 0; i < list.length; i++) {
    if (list[i].instanceKey !== instanceKey) {
      next.push(list[i]);
    }
  }
  return next;
}

/** 候选回填表单：保留用户已填名称；候选带非根路径时优先，否则保留用户路径。 */
export function buildDiscoveryPrefill(candidate: WebDavDiscoveryCandidate, currentName: string,
  currentRootPath: string): WebDavDiscoveryPrefill {
  const prefill: WebDavDiscoveryPrefill = new WebDavDiscoveryPrefill();
  const trimmedName: string = currentName.trim();
  prefill.name = trimmedName.length > 0 ? currentName : candidate.name;
  prefill.host = candidate.host;
  prefill.port = candidate.port;
  prefill.useTls = candidate.useTls;
  if (candidate.rootPath !== DEFAULT_DISCOVERY_PATH) {
    prefill.rootPath = normalizeRemotePath(candidate.rootPath);
  } else {
    const trimmedPath: string = currentRootPath.trim();
    prefill.rootPath = trimmedPath.length > 0 ? normalizeRemotePath(trimmedPath) : DEFAULT_DISCOVERY_PATH;
  }
  return prefill;
}

function discoveryHostWithBrackets(host: string): string {
  const trimmed: string = host.trim();
  if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
    return trimmed;
  }
  if (trimmed.indexOf(':') >= 0) {
    return `[${trimmed}]`;
  }
  return trimmed;
}

/** 候选副标题：始终显式展示端口与根路径。 */
export function discoveryCandidateEndpoint(candidate: WebDavDiscoveryCandidate): string {
  const scheme: string = candidate.useTls ? 'https' : 'http';
  const host: string = discoveryHostWithBrackets(candidate.host);
  return `${scheme}://${host}:${candidate.port}${normalizeRemotePath(candidate.rootPath)}`;
}
