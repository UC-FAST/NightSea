/** SSDP 组播地址与搜索目标。 */
export const DLNA_SSDP_ADDRESS: string = '239.255.255.250';
export const DLNA_SSDP_PORT: number = 1900;
export const DLNA_SSDP_MX_SECONDS: number = 2;
export const DLNA_MEDIA_SERVER_ST: string = 'urn:schemas-upnp-org:device:MediaServer:1';
export const DLNA_CONTENT_DIRECTORY_ST: string =
  'urn:schemas-upnp-org:service:ContentDirectory:1';
export const DLNA_SSDP_SEARCH_TYPES: string[] = [
  DLNA_MEDIA_SERVER_ST,
  DLNA_CONTENT_DIRECTORY_ST
];

function crlfJoin(lines: string[]): string {
  return lines.join('\r\n');
}

export function buildSsdpSearchMessage(searchTarget: string, mxSeconds: number): string {
  const mx: number = Number.isFinite(mxSeconds) && mxSeconds > 0 ? Math.ceil(mxSeconds) : 2;
  return crlfJoin([
    'M-SEARCH * HTTP/1.1',
    `HOST: ${DLNA_SSDP_ADDRESS}:${DLNA_SSDP_PORT}`,
    'MAN: "ssdp:discover"',
    `MX: ${mx}`,
    `ST: ${searchTarget}`,
    'USER-AGENT: HarmonyOS/1.0 UPnP/1.1 NightSea/1.0',
    '',
    ''
  ]);
}

export class DlnaSsdpLocation {
  location: string = '';
  usn: string = '';
  st: string = '';
  server: string = '';
}

function isValidHttpLocation(value: string): boolean {
  const lower: string = value.trim().toLowerCase();
  if (!lower.startsWith('http://') && !lower.startsWith('https://')) {
    return false;
  }
  return value.trim().indexOf(' ') < 0 && value.trim().length > 8;
}

/** 解析 SSDP 搜索响应；仅接受 HTTP 200 且含合法 LOCATION 的响应。 */
export function parseSsdpResponse(raw: string): DlnaSsdpLocation | undefined {
  if (typeof raw !== 'string' || raw.trim().length === 0) {
    return undefined;
  }
  const lines: string[] = raw.replace(/\r\n/g, '\n').split('\n');
  if (lines.length < 2) {
    return undefined;
  }
  const statusLine: string = lines[0].trim();
  if (statusLine.indexOf('HTTP/1.1 200') !== 0 && statusLine.indexOf('HTTP/1.0 200') !== 0) {
    return undefined;
  }
  const headers: Map<string, string> = new Map<string, string>();
  for (let i = 1; i < lines.length; i++) {
    const line: string = lines[i];
    const colon: number = line.indexOf(':');
    if (colon <= 0) {
      continue;
    }
    const key: string = line.substring(0, colon).trim().toLowerCase();
    const value: string = line.substring(colon + 1).trim();
    if (!headers.has(key)) {
      headers.set(key, value);
    }
  }
  const location: string = (headers.get('location') ?? '').trim();
  if (!isValidHttpLocation(location)) {
    return undefined;
  }
  const result: DlnaSsdpLocation = new DlnaSsdpLocation();
  result.location = location;
  result.usn = (headers.get('usn') ?? '').trim();
  result.st = (headers.get('st') ?? headers.get('nt') ?? '').trim();
  result.server = (headers.get('server') ?? '').trim();
  return result;
}

/** 设备发现候选：由 SSDP LOCATION + 设备描述解析得到。 */
export class DlnaDiscoveryCandidate {
  instanceKey: string = '';
  udn: string = '';
  name: string = '';
  manufacturer: string = '';
  modelName: string = '';
  descriptionUrl: string = '';
  controlUrl: string = '';
  host: string = '';
  port: number = 0;
  useTls: boolean = false;
}

export function buildDlnaDiscoveryCandidate(udn: string, name: string, manufacturer: string,
  modelName: string, descriptionUrl: string, controlUrl: string, host: string, port: number,
  useTls: boolean): DlnaDiscoveryCandidate {
  const candidate: DlnaDiscoveryCandidate = new DlnaDiscoveryCandidate();
  candidate.udn = udn.trim();
  candidate.name = name.trim();
  candidate.manufacturer = manufacturer.trim();
  candidate.modelName = modelName.trim();
  candidate.descriptionUrl = descriptionUrl.trim();
  candidate.controlUrl = controlUrl.trim();
  candidate.host = host.trim();
  candidate.port = port;
  candidate.useTls = useTls;
  candidate.instanceKey = candidate.udn.length > 0 ? candidate.udn : candidate.descriptionUrl;
  return candidate;
}

function compareCandidates(left: DlnaDiscoveryCandidate, right: DlnaDiscoveryCandidate): number {
  const nameCompare: number = left.name.localeCompare(right.name);
  if (nameCompare !== 0) {
    return nameCompare;
  }
  const hostCompare: number = left.host.localeCompare(right.host);
  if (hostCompare !== 0) {
    return hostCompare;
  }
  return left.instanceKey.localeCompare(right.instanceKey);
}

export function mergeDlnaDiscoveryCandidate(list: DlnaDiscoveryCandidate[],
  next: DlnaDiscoveryCandidate): DlnaDiscoveryCandidate[] {
  const merged: DlnaDiscoveryCandidate[] = [];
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
  merged.sort(compareCandidates);
  return merged;
}

export function dlnaCandidateEndpoint(candidate: DlnaDiscoveryCandidate): string {
  if (candidate.descriptionUrl.length > 0) {
    return candidate.descriptionUrl;
  }
  const scheme: string = candidate.useTls ? 'https' : 'http';
  return `${scheme}://${candidate.host}:${candidate.port}`;
}
