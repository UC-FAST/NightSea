export const SMB_MDNS_SERVICE_TYPE: string = '_smb._tcp';
export const SMB_DISCOVERY_PORT: number = 445;
export const SMB_PROBE_TIMEOUT_MS: number = 500;
export const SMB_PROBE_CONCURRENCY: number = 24;
export const SMB_PROBE_BUDGET_MS: number = 6000;
export const SMB_PROBE_MAX_HOSTS: number = 254;
const SMB_DISCOVERY_KEY_SEPARATOR: string = '\u0000';

/** SMB 局域网发现候选：mDNS 记录与 445 端口探测结果共用同一结构。 */
export class SmbDiscoveryCandidate {
  instanceKey: string = '';
  name: string = '';
  host: string = '';
  port: number = SMB_DISCOVERY_PORT;
  fromMdns: boolean = false;
}

/** SMB 发现候选回填表单的字段结果。 */
export class SmbDiscoveryPrefill {
  name: string = '';
  host: string = '';
  portText: string = '';
}

export function normalizeSmbMdnsServiceType(type: string): string {
  const trimmed: string = type.trim().toLowerCase();
  let end: number = trimmed.length;
  while (end > 0 && trimmed.charAt(end - 1) === '.') {
    end--;
  }
  return trimmed.substring(0, end);
}

function isValidSmbDiscoveryHost(host: string): boolean {
  return host.length > 0 && host.indexOf(' ') < 0 && host.indexOf('\t') < 0;
}

function isValidSmbDiscoveryPort(port: number): boolean {
  return Number.isFinite(port) && port > 0 && port <= 65535;
}

export function smbDiscoveryCandidateKey(host: string, port: number): string {
  const normalizedHost: string = host.trim().toLowerCase();
  const normalizedPort: number = isValidSmbDiscoveryPort(port) ? Math.floor(port) : SMB_DISCOVERY_PORT;
  return `smb${SMB_DISCOVERY_KEY_SEPARATOR}${normalizedHost}:${normalizedPort}`;
}

export function buildSmbDiscoveryCandidate(name: string, host: string, port: number,
  fromMdns: boolean): SmbDiscoveryCandidate | undefined {
  const trimmedHost: string = host.trim();
  if (!isValidSmbDiscoveryHost(trimmedHost)) {
    return undefined;
  }
  let resolvedPort: number = SMB_DISCOVERY_PORT;
  if (port !== 0) {
    if (!isValidSmbDiscoveryPort(port)) {
      return undefined;
    }
    resolvedPort = Math.floor(port);
  }
  const trimmedName: string = name.trim();
  const candidate: SmbDiscoveryCandidate = new SmbDiscoveryCandidate();
  candidate.instanceKey = smbDiscoveryCandidateKey(trimmedHost, resolvedPort);
  candidate.name = trimmedName.length > 0 ? trimmedName : trimmedHost;
  candidate.host = trimmedHost;
  candidate.port = resolvedPort;
  candidate.fromMdns = fromMdns;
  return candidate;
}

function compareSmbDiscoveryCandidates(left: SmbDiscoveryCandidate, right: SmbDiscoveryCandidate): number {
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

function mergedSmbDiscoveryCandidate(existing: SmbDiscoveryCandidate,
  next: SmbDiscoveryCandidate): SmbDiscoveryCandidate {
  const merged: SmbDiscoveryCandidate = new SmbDiscoveryCandidate();
  merged.instanceKey = next.instanceKey;
  merged.host = next.host;
  merged.port = next.port;
  merged.fromMdns = next.fromMdns || existing.fromMdns;
  const nextHasName: boolean = next.name.length > 0 && next.name !== next.host;
  const existingHasName: boolean = existing.name.length > 0 && existing.name !== existing.host;
  if (nextHasName) {
    merged.name = next.name;
  } else if (existingHasName) {
    merged.name = existing.name;
  } else {
    merged.name = next.name.length > 0 ? next.name : existing.name;
  }
  return merged;
}

/** 按 host:port 去重合并并排序；mDNS 名称优先于 IP 字面量名称，不修改入参。 */
export function mergeSmbDiscoveryCandidate(list: SmbDiscoveryCandidate[],
  next: SmbDiscoveryCandidate): SmbDiscoveryCandidate[] {
  const merged: SmbDiscoveryCandidate[] = [];
  let replaced: boolean = false;
  for (let i = 0; i < list.length; i++) {
    const current: SmbDiscoveryCandidate = list[i];
    if (current.instanceKey === next.instanceKey) {
      merged.push(mergedSmbDiscoveryCandidate(current, next));
      replaced = true;
    } else {
      merged.push(current);
    }
  }
  if (!replaced) {
    merged.push(next);
  }
  merged.sort(compareSmbDiscoveryCandidates);
  return merged;
}

export function removeSmbDiscoveryCandidate(list: SmbDiscoveryCandidate[],
  instanceKey: string): SmbDiscoveryCandidate[] {
  const next: SmbDiscoveryCandidate[] = [];
  for (let i = 0; i < list.length; i++) {
    if (list[i].instanceKey !== instanceKey) {
      next.push(list[i]);
    }
  }
  return next;
}

function smbDiscoveryHostWithBrackets(host: string): string {
  const trimmed: string = host.trim();
  if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
    return trimmed;
  }
  if (trimmed.indexOf(':') >= 0) {
    return `[${trimmed}]`;
  }
  return trimmed;
}

export function smbDiscoveryCandidateEndpoint(candidate: SmbDiscoveryCandidate): string {
  const host: string = smbDiscoveryHostWithBrackets(candidate.host);
  return `smb://${host}:${candidate.port}`;
}

export function buildSmbDiscoveryPrefill(candidate: SmbDiscoveryCandidate,
  currentName: string): SmbDiscoveryPrefill {
  const prefill: SmbDiscoveryPrefill = new SmbDiscoveryPrefill();
  const trimmedName: string = currentName.trim();
  prefill.name = trimmedName.length > 0 ? currentName : candidate.name;
  prefill.host = candidate.host;
  const port: number = isValidSmbDiscoveryPort(candidate.port)
    ? Math.floor(candidate.port) : SMB_DISCOVERY_PORT;
  prefill.portText = port === SMB_DISCOVERY_PORT ? '' : `${port}`;
  return prefill;
}

export function parseIpv4ToInt(ip: string): number | undefined {
  const trimmed: string = ip.trim();
  if (trimmed.length === 0) {
    return undefined;
  }
  const parts: string[] = trimmed.split('.');
  if (parts.length !== 4) {
    return undefined;
  }
  let value: number = 0;
  for (let i = 0; i < parts.length; i++) {
    const part: string = parts[i];
    if (part.length === 0 || part.length > 3) {
      return undefined;
    }
    if (part.length > 1 && part.charAt(0) === '0') {
      return undefined;
    }
    let octet: number = 0;
    for (let j = 0; j < part.length; j++) {
      const code: number = part.charCodeAt(j);
      if (code < 48 || code > 57) {
        return undefined;
      }
      octet = octet * 10 + (code - 48);
    }
    if (octet > 255) {
      return undefined;
    }
    value = value * 256 + octet;
  }
  return value;
}

export function intToIpv4(value: number): string {
  if (!Number.isInteger(value) || value < 0 || value > 4294967295) {
    return '';
  }
  const normalized: number = value >>> 0;
  return `${(normalized >>> 24) & 255}.${(normalized >>> 16) & 255}.${(normalized >>> 8) & 255}.${normalized & 255}`;
}

function isExcludedSmbProbeAddress(value: number): boolean {
  const normalized: number = value >>> 0;
  const firstOctet: number = (normalized >>> 24) & 255;
  if (firstOctet === 0 || firstOctet === 127 || firstOctet >= 224) {
    return true;
  }
  return ((normalized & 0xFFFF0000) >>> 0) === 0xA9FE0000;
}

function isUsableSmbProbePrefix(prefixLength: number): boolean {
  return Number.isFinite(prefixLength) && prefixLength >= 0 && prefixLength <= 30;
}

/** 计算同网段 IPv4 探测目标；/24 以下限制为本地 /24，最多 254 个地址。 */
export function ipv4SubnetProbeTargets(localIp: string, prefixLength: number): string[] {
  const localInt: number | undefined = parseIpv4ToInt(localIp);
  if (localInt === undefined) {
    return [];
  }
  const rawPrefix: number = Number.isFinite(prefixLength) ? Math.floor(prefixLength) : -1;
  if (!isUsableSmbProbePrefix(rawPrefix)) {
    return [];
  }
  const effectivePrefix: number = rawPrefix < 24 ? 24 : rawPrefix;
  const mask: number = (0xFFFFFFFF << (32 - effectivePrefix)) >>> 0;
  const network: number = (localInt & mask) >>> 0;
  const broadcast: number = (network | (~mask >>> 0)) >>> 0;
  const targets: string[] = [];
  if (broadcast <= network + 1) {
    return targets;
  }
  for (let value = network + 1; value < broadcast; value++) {
    if (value === localInt || isExcludedSmbProbeAddress(value)) {
      continue;
    }
    const ip: string = intToIpv4(value);
    if (ip.length > 0) {
      targets.push(ip);
    }
    if (targets.length >= SMB_PROBE_MAX_HOSTS) {
      break;
    }
  }
  return targets;
}
