import {
  isValidWebDavPort,
  PROTOCOL_DLNA,
  WebDavConnection
} from '../../model/WebDavConnection';
import { DlnaXmlNode, parseDlnaXml } from './DlnaXml';

const CONTENT_DIRECTORY_MARKER: string = 'contentdirectory';

/** DLNA/UPnP MediaServer 连接扩展配置，序列化存入 WebDavConnection.protocolConfig。 */
export class DlnaConnectionConfig {
  udn: string = '';
  friendlyName: string = '';
  manufacturer: string = '';
  modelName: string = '';
  descriptionUrl: string = '';
  controlUrl: string = '';
  serviceType: string = '';
  eventUrl: string = '';
}

export class DlnaParsedDescription {
  config: DlnaConnectionConfig = new DlnaConnectionConfig();
  valid: boolean = false;
}

export function isDlnaConnection(connection: WebDavConnection): boolean {
  return connection.protocol === PROTOCOL_DLNA;
}

export function protocolIsDlna(protocol: string): boolean {
  return protocol.trim().toLowerCase() === PROTOCOL_DLNA;
}

export function emptyDlnaConfig(): DlnaConnectionConfig {
  return new DlnaConnectionConfig();
}

/** 从 protocolConfig 解析 DLNA 配置；缺失或损坏字段回退空串，不抛出异常。 */
export function parseDlnaConnectionConfig(raw: string): DlnaConnectionConfig {
  const config: DlnaConnectionConfig = new DlnaConnectionConfig();
  if (typeof raw !== 'string' || raw.trim().length === 0) {
    return config;
  }
  try {
    const parsed: DlnaConnectionConfig | null = JSON.parse(raw) as DlnaConnectionConfig | null;
    if (parsed === null || parsed === undefined || typeof parsed !== 'object') {
      return config;
    }
    config.udn = typeof parsed.udn === 'string' ? parsed.udn.trim() : '';
    config.friendlyName = typeof parsed.friendlyName === 'string' ? parsed.friendlyName.trim() : '';
    config.manufacturer = typeof parsed.manufacturer === 'string' ? parsed.manufacturer.trim() : '';
    config.modelName = typeof parsed.modelName === 'string' ? parsed.modelName.trim() : '';
    config.descriptionUrl = typeof parsed.descriptionUrl === 'string' ? parsed.descriptionUrl.trim() : '';
    config.controlUrl = typeof parsed.controlUrl === 'string' ? parsed.controlUrl.trim() : '';
    config.serviceType = typeof parsed.serviceType === 'string' ? parsed.serviceType.trim() : '';
    config.eventUrl = typeof parsed.eventUrl === 'string' ? parsed.eventUrl.trim() : '';
  } catch (err) { // silent-ok: 历史/损坏配置按空配置处理
    return new DlnaConnectionConfig();
  }
  return config;
}

export function serializeDlnaConnectionConfig(config: DlnaConnectionConfig): string {
  const plain: DlnaConnectionConfig = new DlnaConnectionConfig();
  plain.udn = config.udn;
  plain.friendlyName = config.friendlyName;
  plain.manufacturer = config.manufacturer;
  plain.modelName = config.modelName;
  plain.descriptionUrl = config.descriptionUrl;
  plain.controlUrl = config.controlUrl;
  plain.serviceType = config.serviceType;
  plain.eventUrl = config.eventUrl;
  return JSON.stringify(plain);
}

/** 构造新建/编辑 DLNA 连接表单的草稿，仅携带用户输入的描述地址。 */
export function buildDlnaDraftConnection(descriptionUrl: string, name: string,
  connectionId: string): WebDavConnection {
  const draft: WebDavConnection = new WebDavConnection();
  draft.id = connectionId;
  draft.protocol = PROTOCOL_DLNA;
  draft.name = name.trim();
  draft.rootPath = '/';
  draft.port = 80;
  draft.useTls = false;
  draft.hasPassword = false;
  draft.allowSelfSigned = false;
  const config: DlnaConnectionConfig = new DlnaConnectionConfig();
  config.descriptionUrl = descriptionUrl.trim();
  draft.protocolConfig = serializeDlnaConnectionConfig(config);
  return draft;
}

export function descriptionUrlForDlnaDraft(draft: WebDavConnection): string {
  if (!isDlnaConnection(draft)) {
    return '';
  }
  return parseDlnaConnectionConfig(draft.protocolConfig).descriptionUrl.trim();
}

export function isValidDlnaDescriptionUrl(url: string): boolean {
  const trimmed: string = url.trim();
  if (trimmed.length === 0 || trimmed.indexOf(' ') >= 0) {
    return false;
  }
  return parseHttpUrl(trimmed) !== undefined;
}

/** 解析绝对 http/https URL 的 host/port/useTls；无路径限制。 */
export class DlnaHttpUrl {
  scheme: string = '';
  host: string = '';
  port: number = 0;
  useTls: boolean = false;
  pathAndQuery: string = '/';
  origin: string = '';
}

export function parseHttpUrl(raw: string): DlnaHttpUrl | undefined {
  const trimmed: string = raw.trim();
  const lower: string = trimmed.toLowerCase();
  let scheme: string = '';
  let rest: string = '';
  if (lower.startsWith('http://')) {
    scheme = 'http';
    rest = trimmed.substring(7);
  } else if (lower.startsWith('https://')) {
    scheme = 'https';
    rest = trimmed.substring(8);
  } else {
    return undefined;
  }
  let endAuthority: number = rest.length;
  const slash: number = rest.indexOf('/');
  const query: number = rest.indexOf('?');
  const hash: number = rest.indexOf('#');
  if (slash >= 0 && slash < endAuthority) {
    endAuthority = slash;
  }
  if (query >= 0 && query < endAuthority) {
    endAuthority = query;
  }
  if (hash >= 0 && hash < endAuthority) {
    endAuthority = hash;
  }
  const authority: string = rest.substring(0, endAuthority);
  if (authority.length === 0 || authority.indexOf('@') >= 0 || authority.indexOf(' ') >= 0) {
    return undefined;
  }
  let host: string = authority;
  let port: number = scheme === 'https' ? 443 : 80;
  if (authority.startsWith('[')) {
    const close: number = authority.indexOf(']');
    if (close < 0) {
      return undefined;
    }
    host = authority.substring(0, close + 1);
    const after: string = authority.substring(close + 1);
    if (after.length > 0) {
      if (!after.startsWith(':')) {
        return undefined;
      }
      const parsedPort: number = Number(after.substring(1));
      if (!isValidWebDavPort(parsedPort)) {
        return undefined;
      }
      port = Math.floor(parsedPort);
    }
  } else {
    const colon: number = authority.lastIndexOf(':');
    if (colon >= 0) {
      host = authority.substring(0, colon);
      const portText: string = authority.substring(colon + 1);
      if (portText.length === 0) {
        return undefined;
      }
      const parsedPort: number = Number(portText);
      if (!isValidWebDavPort(parsedPort)) {
        return undefined;
      }
      port = Math.floor(parsedPort);
    }
  }
  host = host.trim();
  if (host.length === 0 || host.indexOf(' ') >= 0) {
    return undefined;
  }
  let path: string = rest.substring(endAuthority);
  const fragmentAt: number = path.indexOf('#');
  if (fragmentAt >= 0) {
    path = path.substring(0, fragmentAt);
  }
  if (path.length === 0) {
    path = '/';
  } else if (!path.startsWith('/')) {
    path = `/${path}`;
  }
  const result: DlnaHttpUrl = new DlnaHttpUrl();
  result.scheme = scheme;
  result.host = host;
  result.port = port;
  result.useTls = scheme === 'https';
  result.pathAndQuery = path;
  result.origin = `${scheme}://${host}:${port}`;
  return result;
}

function pathWithoutQuery(path: string): string {
  const query: number = path.indexOf('?');
  const withoutQuery: string = query >= 0 ? path.substring(0, query) : path;
  const hash: number = withoutQuery.indexOf('#');
  return hash >= 0 ? withoutQuery.substring(0, hash) : withoutQuery;
}

/** 以 base（完整 URL，含路径）为基准解析相对/绝对引用为标准 URL；失败返回空串。 */
export function resolveDlnaUrl(baseUrl: string, reference: string): string {
  const ref: string = reference.trim();
  if (ref.length === 0) {
    return '';
  }
  const lower: string = ref.toLowerCase();
  if (lower.startsWith('http://') || lower.startsWith('https://')) {
    return parseHttpUrl(ref) === undefined ? '' : ref;
  }
  const base: DlnaHttpUrl | undefined = parseHttpUrl(baseUrl);
  if (base === undefined) {
    return '';
  }
  let resolvedPath: string = ref;
  if (ref.startsWith('//')) {
    return `${base.scheme}:${ref}`;
  }
  if (ref.startsWith('/')) {
    resolvedPath = ref;
  } else {
    const basePath: string = pathWithoutQuery(base.pathAndQuery);
    const slash: number = basePath.lastIndexOf('/');
    const dir: string = slash >= 0 ? basePath.substring(0, slash + 1) : '/';
    resolvedPath = `${dir}${ref}`;
  }
  const queryRelative: string = resolvePathDots(resolvedPath);
  if (queryRelative.length === 0) {
    return '';
  }
  return `${base.scheme}://${hostForUrl(base.host)}:${base.port}${queryRelative}`;
}

function hostForUrl(host: string): string {
  if (host.startsWith('[') || host.indexOf(':') < 0) {
    return host;
  }
  return `[${host}]`;
}

function resolvePathDots(path: string): string {
  const query: number = path.indexOf('?');
  const pathname: string = query >= 0 ? path.substring(0, query) : path;
  const suffix: string = query >= 0 ? path.substring(query) : '';
  const segments: string[] = pathname.split('/');
  const output: string[] = [];
  for (let i = 0; i < segments.length; i++) {
    const segment: string = segments[i];
    if (segment === '' || segment === '.') {
      if (i === segments.length - 1 && segment === '') {
        output.push('');
      }
      continue;
    }
    if (segment === '..') {
      if (output.length > 0) {
        output.pop();
      }
      if (i === segments.length - 1) {
        output.push('');
      }
      continue;
    }
    output.push(segment);
  }
  let normalized: string = `/${output.join('/')}`;
  if (!normalized.startsWith('/')) {
    normalized = `/${normalized}`;
  }
  if (segments.length > 0 && segments[segments.length - 1] === '' && !normalized.endsWith('/')) {
    normalized = `${normalized}/`;
  }
  return `${normalized}${suffix}`;
}

/** 解析 UPnP device description XML；未找到 ContentDirectory 服务或关键字段缺失时 valid=false。 */
export function parseDlnaDeviceDescription(xml: string, descriptionUrl: string): DlnaParsedDescription {
  const result: DlnaParsedDescription = new DlnaParsedDescription();
  const root: DlnaXmlNode | undefined = parseDlnaXml(xml);
  if (root === undefined || root.name !== 'root') {
    return result;
  }
  const device: DlnaXmlNode | undefined = root.firstChild('device');
  if (device === undefined) {
    return result;
  }
  const config: DlnaConnectionConfig = result.config;
  config.descriptionUrl = descriptionUrl.trim();
  config.friendlyName = device.textOf('friendlyName');
  config.manufacturer = device.textOf('manufacturer');
  config.modelName = device.textOf('modelName');
  config.udn = device.textOf('udn');
  const services: DlnaXmlNode[] = device.findDescendants('service');
  let selected: DlnaXmlNode | undefined = undefined;
  for (let i = 0; i < services.length; i++) {
    const serviceType: string = services[i].textOf('servicetype').toLowerCase();
    if (serviceType.indexOf(CONTENT_DIRECTORY_MARKER) >= 0) {
      selected = services[i];
      if (serviceType.endsWith(':1')) {
        break;
      }
    }
  }
  if (selected === undefined) {
    return result;
  }
  config.serviceType = selected.textOf('servicetype');
  const rawControl: string = selected.textOf('controlurl');
  const rawEvent: string = selected.textOf('eventSubURL');
  config.controlUrl = resolveDlnaUrl(config.descriptionUrl, rawControl);
  if (rawEvent.length > 0) {
    config.eventUrl = resolveDlnaUrl(config.descriptionUrl, rawEvent);
  }
  if (config.udn.length === 0 || config.controlUrl.length === 0 ||
    parseHttpUrl(config.controlUrl) === undefined) {
    return result;
  }
  if (config.friendlyName.length === 0) {
    const descriptionUrlInfo: DlnaHttpUrl | undefined = parseHttpUrl(config.descriptionUrl);
    config.friendlyName = descriptionUrlInfo !== undefined ? descriptionUrlInfo.host : config.udn;
  }
  result.valid = true;
  return result;
}

/** 由已解析配置生成保存用连接；保留已有 id/名称/自签名设置。 */
export function buildDlnaConnection(config: DlnaConnectionConfig, connectionId: string,
  preferredName: string): WebDavConnection {
  const connection: WebDavConnection = new WebDavConnection();
  connection.id = connectionId;
  connection.protocol = PROTOCOL_DLNA;
  connection.name = preferredName.trim().length > 0 ? preferredName.trim() : config.friendlyName;
  const endpoint: DlnaHttpUrl | undefined = parseHttpUrl(config.controlUrl);
  if (endpoint !== undefined) {
    connection.host = endpoint.host;
    connection.port = endpoint.port;
    connection.useTls = endpoint.useTls;
  }
  connection.rootPath = '/';
  connection.username = '';
  connection.hasPassword = false;
  connection.protocolConfig = serializeDlnaConnectionConfig(config);
  return connection;
}

export function isValidDlnaConnection(connection: WebDavConnection): boolean {
  if (!isDlnaConnection(connection)) {
    return false;
  }
  if (connection.host.trim().length === 0 || !isValidWebDavPort(connection.port)) {
    return false;
  }
  const config: DlnaConnectionConfig = parseDlnaConnectionConfig(connection.protocolConfig);
  return config.udn.length > 0 && config.controlUrl.length > 0 &&
    parseHttpUrl(config.controlUrl) !== undefined;
}

/** DLNA 连接副标题：协议标记 + 设备控制地址。 */
export function dlnaConnectionSubtitle(connection: WebDavConnection): string {
  const config: DlnaConnectionConfig = parseDlnaConnectionConfig(connection.protocolConfig);
  const endpoint: DlnaHttpUrl | undefined = parseHttpUrl(config.controlUrl.length > 0
    ? config.controlUrl : config.descriptionUrl);
  if (endpoint !== undefined) {
    const defaultPort: number = endpoint.useTls ? 443 : 80;
    const portPart: string = endpoint.port === defaultPort ? '' : `:${endpoint.port}`;
    return `DLNA · ${endpoint.scheme}://${endpoint.host}${portPart}`;
  }
  return `DLNA · ${connection.host}`;
}
