export const MAX_WEBDAV_PUT_REDIRECTS: number = 3;

class ParsedHttpUrl {
  scheme: string = '';
  host: string = '';
  port: string = '';
  authority: string = '';
  pathAndQuery: string = '/';
}

function defaultPortForScheme(scheme: string): string {
  return scheme === 'https' ? '443' : '80';
}

function isDigits(value: string): boolean {
  if (value.length === 0) {
    return false;
  }
  for (let i = 0; i < value.length; i++) {
    const code: number = value.charCodeAt(i);
    if (code < 48 || code > 57) {
      return false;
    }
  }
  return true;
}

function pathOnly(pathAndQuery: string): string {
  const query: number = pathAndQuery.indexOf('?');
  return query >= 0 ? pathAndQuery.substring(0, query) : pathAndQuery;
}

function normalizePathPart(path: string): string {
  const segments: string[] = path.split('/');
  const stack: string[] = [];
  for (let i = 0; i < segments.length; i++) {
    const segment: string = segments[i];
    if (segment.length === 0 || segment === '.') {
      continue;
    }
    if (segment === '..') {
      if (stack.length > 0) {
        stack.pop();
      }
      continue;
    }
    stack.push(segment);
  }
  let normalized: string = `/${stack.join('/')}`;
  const trailing: boolean = path.endsWith('/') || path.endsWith('/.') || path.endsWith('/..');
  if (trailing && normalized !== '/') {
    normalized += '/';
  }
  return normalized;
}

function normalizePathAndQuery(tail: string): string {
  const queryIndex: number = tail.indexOf('?');
  const path: string = queryIndex >= 0 ? tail.substring(0, queryIndex) : tail;
  const query: string = queryIndex >= 0 ? tail.substring(queryIndex) : '';
  const normalizedPath: string = normalizePathPart(path.length === 0 ? '/' : path);
  return `${normalizedPath}${query}`;
}

function parseHttpUrl(raw: string): ParsedHttpUrl | undefined {
  const schemeEnd: number = raw.indexOf('://');
  if (schemeEnd <= 0) {
    return undefined;
  }
  const scheme: string = raw.substring(0, schemeEnd).toLowerCase();
  if (scheme !== 'http' && scheme !== 'https') {
    return undefined;
  }
  const rest: string = raw.substring(schemeEnd + 3);
  let authorityEnd: number = -1;
  for (let i = 0; i < rest.length; i++) {
    const ch: string = rest.charAt(i);
    if (ch === '/' || ch === '?' || ch === '#') {
      authorityEnd = i;
      break;
    }
  }
  const authority: string = authorityEnd >= 0 ? rest.substring(0, authorityEnd) : rest;
  if (authority.length === 0) {
    return undefined;
  }
  let tail: string = authorityEnd >= 0 ? rest.substring(authorityEnd) : '/';
  const hashIndex: number = tail.indexOf('#');
  if (hashIndex >= 0) {
    tail = tail.substring(0, hashIndex);
  }
  if (tail.length === 0 || tail.charAt(0) === '?') {
    tail = `/${tail}`;
  }
  let host: string = '';
  let port: string = '';
  if (authority.charAt(0) === '[') {
    const close: number = authority.indexOf(']');
    if (close <= 0) {
      return undefined;
    }
    host = authority.substring(0, close + 1);
    if (close + 1 < authority.length) {
      if (authority.charAt(close + 1) !== ':') {
        return undefined;
      }
      port = authority.substring(close + 2);
    }
  } else {
    const firstColon: number = authority.indexOf(':');
    const lastColon: number = authority.lastIndexOf(':');
    if (firstColon >= 0 && firstColon === lastColon) {
      host = authority.substring(0, firstColon);
      port = authority.substring(firstColon + 1);
    } else {
      host = authority;
    }
  }
  if (host.length === 0) {
    return undefined;
  }
  if (port.length > 0 && !isDigits(port)) {
    return undefined;
  }
  const parsed: ParsedHttpUrl = new ParsedHttpUrl();
  parsed.scheme = scheme;
  parsed.host = host.toLowerCase();
  parsed.port = port.length > 0 ? port : defaultPortForScheme(scheme);
  parsed.authority = authority;
  parsed.pathAndQuery = normalizePathAndQuery(tail);
  return parsed;
}

/** PUT 只跟随 307/308（保持方法与请求体）；301/302/303 不自动跟随。 */
export function isFollowablePutRedirect(status: number): boolean {
  return status === 307 || status === 308;
}

/**
 * 解析重定向 Location 并确保与 baseUrl 同源；返回可请求的完整 URL。
 * 跨源、非法 URL、缺少 Location 返回空串。
 */
export function resolveSameOriginRedirect(baseUrl: string, location: string): string {
  const trimmed: string = location.trim();
  if (trimmed.length === 0 || trimmed.indexOf(' ') >= 0) {
    return '';
  }
  const base: ParsedHttpUrl | undefined = parseHttpUrl(baseUrl);
  if (base === undefined) {
    return '';
  }
  let candidate: string = '';
  const lower: string = trimmed.toLowerCase();
  const colon: number = trimmed.indexOf(':');
  const slash: number = trimmed.indexOf('/');
  const isHttpAbsolute: boolean = lower.startsWith('http://') || lower.startsWith('https://');
  if (colon >= 0 && (slash < 0 || colon < slash) && !isHttpAbsolute) {
    return '';
  }
  if (isHttpAbsolute) {
    candidate = trimmed;
  } else if (trimmed.startsWith('//')) {
    candidate = `${base.scheme}:${trimmed}`;
  } else if (trimmed.startsWith('/')) {
    candidate = `${base.scheme}://${base.authority}${trimmed}`;
  } else if (trimmed.startsWith('?')) {
    candidate = `${base.scheme}://${base.authority}${pathOnly(base.pathAndQuery)}${trimmed}`;
  } else {
    const basePath: string = pathOnly(base.pathAndQuery);
    const slash: number = basePath.lastIndexOf('/');
    const directory: string = slash >= 0 ? basePath.substring(0, slash + 1) : '/';
    candidate = `${base.scheme}://${base.authority}${directory}${trimmed}`;
  }
  const target: ParsedHttpUrl | undefined = parseHttpUrl(candidate);
  if (target === undefined) {
    return '';
  }
  if (target.scheme !== base.scheme || target.host !== base.host || target.port !== base.port) {
    return '';
  }
  return `${target.scheme}://${target.authority}${target.pathAndQuery}`;
}
