import {
  MUSIC_WEB_MAX_ID_LENGTH, resolveStaticAsset, StaticAssetSpec, tryDecodeUriComponent
} from './MusicWebProtocol';

export enum WebRouteKind {
  STATIC = 0,
  LIBRARY = 1,
  LYRICS = 2,
  COVER = 3,
  STREAM = 4,
  FAVORITE = 5,
  NOT_FOUND = 6,
  METHOD_NOT_ALLOWED = 7,
  BAD_REQUEST = 8
}

export class WebRoute {
  kind: WebRouteKind = WebRouteKind.NOT_FOUND;
  /** 歌词/封面/音频/收藏接口的歌曲 id（已解码）。 */
  id: string = '';
  /** /api/library 的 rev 查询参数。 */
  rev: string = '';
  allowedMethods: string = '';
  asset: StaticAssetSpec | undefined = undefined;
}

const LYRICS_PREFIX: string = '/api/lyrics/';
const COVER_PREFIX: string = '/api/cover/';
const STREAM_PREFIX: string = '/api/stream/';
const FAVORITE_PREFIX: string = '/api/favorite/';

function isValidWebSongId(id: string): boolean {
  if (id.length === 0 || id.length > MUSIC_WEB_MAX_ID_LENGTH) {
    return false;
  }
  if (id.indexOf('/') >= 0 || id.indexOf('\\') >= 0) {
    return false;
  }
  if (id === '.' || id === '..') {
    return false;
  }
  for (let i = 0; i < id.length; i++) {
    const code: number = id.charCodeAt(i);
    if (code < 32 || code === 127) {
      return false;
    }
  }
  return true;
}

function isMethodAllowed(method: string, allowedMethods: string): boolean {
  const allowed: string[] = allowedMethods.split(',');
  for (let i = 0; i < allowed.length; i++) {
    if (allowed[i].trim() === method) {
      return true;
    }
  }
  return false;
}

/** 前缀未命中返回 undefined；命中则返回该 id 路由的解析结果（含 404/405/400）。 */
function resolveIdRoute(method: string, path: string, prefix: string, allowedMethods: string,
  kind: WebRouteKind): WebRoute | undefined {
  if (!path.startsWith(prefix)) {
    return undefined;
  }
  const route: WebRoute = new WebRoute();
  const rawId: string = path.substring(prefix.length);
  if (rawId.length === 0 || rawId.indexOf('/') >= 0) {
    route.kind = WebRouteKind.NOT_FOUND;
    return route;
  }
  const id: string | undefined = tryDecodeUriComponent(rawId);
  if (id === undefined) {
    route.kind = WebRouteKind.BAD_REQUEST;
    return route;
  }
  if (!isValidWebSongId(id)) {
    route.kind = WebRouteKind.NOT_FOUND;
    return route;
  }
  if (!isMethodAllowed(method, allowedMethods)) {
    route.kind = WebRouteKind.METHOD_NOT_ALLOWED;
    route.allowedMethods = allowedMethods;
    return route;
  }
  route.kind = kind;
  route.id = id;
  return route;
}

/**
 * 把已解析的请求行映射到路由；纯函数，不触碰宿主数据。
 * 路由：`/` 与 `/assets/*`（GET/HEAD）、`/api/library`（GET）、`/api/lyrics|cover/<id>`（GET）、
 * `/api/stream/<id>`（GET/HEAD）、`/api/favorite/<id>`（POST）。
 */
export function resolveWebRoute(method: string, path: string, query: Map<string, string>): WebRoute {
  const route: WebRoute = new WebRoute();
  const upperMethod: string = method.toUpperCase();
  if (path.length === 0 || path.charCodeAt(0) !== 47) {
    route.kind = WebRouteKind.BAD_REQUEST;
    return route;
  }
  const asset: StaticAssetSpec | undefined = resolveStaticAsset(path);
  if (asset !== undefined) {
    if (upperMethod !== 'GET' && upperMethod !== 'HEAD') {
      route.kind = WebRouteKind.METHOD_NOT_ALLOWED;
      route.allowedMethods = 'GET, HEAD';
      return route;
    }
    route.kind = WebRouteKind.STATIC;
    route.asset = asset;
    return route;
  }
  if (path === '/api/library') {
    if (upperMethod !== 'GET') {
      route.kind = WebRouteKind.METHOD_NOT_ALLOWED;
      route.allowedMethods = 'GET';
      return route;
    }
    route.kind = WebRouteKind.LIBRARY;
    route.rev = query.get('rev') ?? '';
    return route;
  }
  const lyrics: WebRoute | undefined =
    resolveIdRoute(upperMethod, path, LYRICS_PREFIX, 'GET', WebRouteKind.LYRICS);
  if (lyrics !== undefined) {
    return lyrics;
  }
  const cover: WebRoute | undefined =
    resolveIdRoute(upperMethod, path, COVER_PREFIX, 'GET', WebRouteKind.COVER);
  if (cover !== undefined) {
    return cover;
  }
  const stream: WebRoute | undefined =
    resolveIdRoute(upperMethod, path, STREAM_PREFIX, 'GET, HEAD', WebRouteKind.STREAM);
  if (stream !== undefined) {
    return stream;
  }
  const favorite: WebRoute | undefined =
    resolveIdRoute(upperMethod, path, FAVORITE_PREFIX, 'POST', WebRouteKind.FAVORITE);
  if (favorite !== undefined) {
    return favorite;
  }
  route.kind = WebRouteKind.NOT_FOUND;
  return route;
}
