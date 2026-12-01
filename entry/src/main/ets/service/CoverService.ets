import { http } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { MS_PER_SECOND } from '../common/Constants';
import { Logger } from '../common/Logger';
import { delay } from '../common/Delay';
import { NETWORK_RETRY_DELAY_MS } from '../common/Timing';
import {
  buildSearchUrl,
  buildSongDetailUrl,
  isApiRejected,
  LyricsApi,
  parseAlbumSongId,
  parseSongCoverUrl,
  parseSongId
} from '../common/LyricsApi';
import { buildQqCoverUrl, buildQqSearchUrl, parseQqAlbumMid, QqLyricsApi } from '../common/QqLyricsApi';
import { buildItunesSearchUrl, ItunesApi, parseItunesCoverUrl } from '../common/ItunesApi';
import { normalizeAlbumName } from '../common/LyricsQuery';

const REQUEST_TIMEOUT_MS: number = 8000;
const NETEASE_INTERVAL_MS: number = 500;
const QQ_INTERVAL_MS: number = 500;
const QQ_BACKOFF_MS: number = 10000;
const ITUNES_INTERVAL_MS: number = 3000;
const ITUNES_BACKOFF_MS: number = 60000;

const NET_EASE_HEADERS: Record<string, string> = {
  'User-Agent': LyricsApi.USER_AGENT,
  'Referer': LyricsApi.REFERER,
  'Accept': 'application/json'
};

const NET_EASE_IMAGE_HEADERS: Record<string, string> = {
  'User-Agent': LyricsApi.USER_AGENT,
  'Referer': LyricsApi.REFERER,
  'Accept': 'image/*'
};

const QQ_HEADERS: Record<string, string> = {
  'User-Agent': QqLyricsApi.USER_AGENT,
  'Referer': QqLyricsApi.REFERER,
  'Accept': 'application/json'
};

const QQ_IMAGE_HEADERS: Record<string, string> = {
  'User-Agent': QqLyricsApi.USER_AGENT,
  'Referer': QqLyricsApi.REFERER,
  'Accept': 'image/*'
};

const ITUNES_HEADERS: Record<string, string> = {
  'User-Agent': ItunesApi.USER_AGENT,
  'Accept': 'application/json'
};

const ITUNES_IMAGE_HEADERS: Record<string, string> = {
  'User-Agent': ItunesApi.USER_AGENT,
  'Accept': 'image/*'
};

/** 封面下载结果：原始字节 + 实际命中的来源（netease / qq / itunes）。 */
export class CoverResult {
  data: ArrayBuffer;
  source: string;

  constructor(data: ArrayBuffer, source: string) {
    this.data = data;
    this.source = source;
  }
}

/**
 * 在线封面：按 网易云 -> QQ 音乐 -> iTunes 的顺序逐个尝试，前一个源拿到封面就停止。
 * 每个源独立限速；失败时进入冷却，避免批量补封面触发限流。
 * 只上传「歌名 + 歌手」「专辑名」，不上传音频或用户信息。
 */
export class CoverService {
  private static readonly instance: CoverService = new CoverService();

  static getInstance(): CoverService {
    return CoverService.instance;
  }

  /** 最近一次 fetchCover 是否被网易云限流，供批量任务决定是否退避。 */
  private rateLimited: boolean = false;
  /** 专辑兜底结果缓存：key 为归一化专辑名#歌手，同一张专辑的歌曲共用一次下载。 */
  private albumCovers: Map<string, ArrayBuffer> = new Map<string, ArrayBuffer>();
  /** 已确认找不到封面的专辑，避免同一张专辑的每首歌都重新搜索。 */
  private albumMisses: Set<string> = new Set<string>();
  /** 相册级负向缓存：所有来源都未找到，同专辑后续歌曲直接跳过逐首联网。 */
  private albumAllMisses: Set<string> = new Set<string>();

  private neteaseNextAt: number = 0;
  private qqNextAt: number = 0;
  private qqBlockedUntil: number = 0;
  private itunesNextAt: number = 0;
  private itunesBlockedUntil: number = 0;

  wasRateLimited(): boolean {
    return this.rateLimited;
  }

  private collectionCacheKey(collection: string, artist: string): string {
    const albumKey: string = normalizeAlbumName(collection);
    if (albumKey.length < 2) {
      return '';
    }
    return `${albumKey}#${artist.trim().toLowerCase()}`;
  }

  /** 清空相册级内存缓存；清缓存/退出时调用，避免负向缓存跳过重新拉取。 */
  clearMemoryCaches(): void {
    this.albumCovers.clear();
    this.albumMisses.clear();
    this.albumAllMisses.clear();
  }

  /**
   * 取封面：网易云（歌曲 -> 专辑兜底）-> QQ 音乐 -> iTunes。
   * collection 为专辑名或文件夹名（调用方已过滤掉「音乐」这类通用目录名）。
   */
  async fetchCover(title: string, artist: string, durationMs: number,
    collection: string = ''): Promise<CoverResult | undefined> {
    this.rateLimited = false;
    if (title.trim().length === 0) {
      return undefined;
    }
    const durationSec: number = Math.floor(durationMs / MS_PER_SECOND);
    const cacheKey: string = collection.trim().length > 0 ? this.collectionCacheKey(collection, artist) : '';
    if (cacheKey.length > 0) {
      const cached: ArrayBuffer | undefined = this.albumCovers.get(cacheKey);
      if (cached !== undefined) {
        Logger.info('Cover', `album cache hit: ${collection}`);
        return new CoverResult(cached, 'album');
      }
      if (this.albumAllMisses.has(cacheKey)) {
        Logger.info('Cover', `album skipped: ${collection}`);
        return undefined;
      }
    }

    const netease: ArrayBuffer | undefined = await this.fetchNeteaseCover(title, artist, durationSec, collection);
    if (netease !== undefined) {
      if (cacheKey.length > 0) {
        this.albumCovers.set(cacheKey, netease);
      }
      Logger.info('Cover', 'source: netease');
      return new CoverResult(netease, 'netease');
    }

    const qq: ArrayBuffer | undefined = await this.fetchQqCover(title, artist, durationSec);
    if (qq !== undefined) {
      if (cacheKey.length > 0) {
        this.albumCovers.set(cacheKey, qq);
      }
      Logger.info('Cover', 'source: qq');
      return new CoverResult(qq, 'qq');
    }

    const itunes: ArrayBuffer | undefined = await this.fetchItunesCover(title, artist, durationSec);
    if (itunes !== undefined) {
      if (cacheKey.length > 0) {
        this.albumCovers.set(cacheKey, itunes);
      }
      Logger.info('Cover', 'source: itunes');
      return new CoverResult(itunes, 'itunes');
    }

    if (cacheKey.length > 0) {
      this.albumAllMisses.add(cacheKey);
    }
    Logger.info('Cover', 'all sources miss');
    return undefined;
  }

  private async waitNetease(): Promise<void> {
    const now: number = Date.now();
    if (this.neteaseNextAt > now) {
      await delay(this.neteaseNextAt - now);
    }
    this.neteaseNextAt = Date.now() + NETEASE_INTERVAL_MS;
  }

  private async waitQq(): Promise<boolean> {
    const now: number = Date.now();
    if (this.qqBlockedUntil > now) {
      return false;
    }
    if (this.qqNextAt > now) {
      await delay(this.qqNextAt - now);
    }
    this.qqNextAt = Date.now() + QQ_INTERVAL_MS;
    return true;
  }

  private async waitItunes(): Promise<boolean> {
    const now: number = Date.now();
    if (this.itunesBlockedUntil > now) {
      return false;
    }
    if (this.itunesNextAt > now) {
      await delay(this.itunesNextAt - now);
    }
    this.itunesNextAt = Date.now() + ITUNES_INTERVAL_MS;
    return true;
  }

  /** 网易云：歌曲搜索 -> 专辑封面；失败后按专辑名兜底。 */
  private async fetchNeteaseCover(title: string, artist: string, durationSec: number,
    collection: string): Promise<ArrayBuffer | undefined> {
    await this.waitNetease();
    const searchText: string = await this.searchNetease(title, artist);
    if (searchText.length > 0) {
      const songId: string = parseSongId(searchText, title, artist, durationSec, (detail: string) => {
        Logger.warn('Cover', `netease search parse failed: ${detail}`);
      });
      if (songId.length > 0) {
        const data: ArrayBuffer | undefined = await this.coverOfSong(songId);
        if (data !== undefined) {
          return data;
        }
      }
    }
    if (this.rateLimited || collection.trim().length === 0) {
      return undefined;
    }
    await this.waitNetease();
    return await this.fetchCollectionCover(collection, artist);
  }

  /** 网易云搜索；被限流或失败时退避重试一次。 */
  private async searchNetease(title: string, artist: string): Promise<string> {
    const searchUrl: string = buildSearchUrl(title, artist);
    let searchText: string = await this.getText(searchUrl, NET_EASE_HEADERS, true);
    if (searchText.length === 0) {
      await delay(NETWORK_RETRY_DELAY_MS);
      searchText = await this.getText(searchUrl, NET_EASE_HEADERS, true);
      if (searchText.length > 0) {
        this.rateLimited = false;
      }
    }
    return searchText;
  }

  /** 网易云歌曲 id -> 详情里的专辑封面图片。 */
  private async coverOfSong(id: string): Promise<ArrayBuffer | undefined> {
    const detailText: string = await this.getText(buildSongDetailUrl(id), NET_EASE_HEADERS, true);
    if (detailText.length === 0) {
      return undefined;
    }
    const coverUrl: string = parseSongCoverUrl(detailText, (detail: string) => {
      Logger.warn('Cover', `netease detail parse failed: ${detail}`);
    });
    if (coverUrl.length === 0) {
      return undefined;
    }
    return await this.getBinary(coverUrl, NET_EASE_IMAGE_HEADERS);
  }

  /** 网易云专辑名兜底：按专辑名搜索并匹配同名专辑，同一张专辑只下载一次。 */
  private async fetchCollectionCover(collection: string,
    artist: string): Promise<ArrayBuffer | undefined> {
    const key: string = this.collectionCacheKey(collection, artist);
    if (key.length === 0) {
      return undefined;
    }
    const cached: ArrayBuffer | undefined = this.albumCovers.get(key);
    if (cached !== undefined) {
      return cached;
    }
    if (this.albumMisses.has(key)) {
      return undefined;
    }
    const searchText: string = await this.searchNetease(collection, artist);
    if (searchText.length === 0) {
      return undefined;
    }
    const albumSongId: string = parseAlbumSongId(searchText, collection, artist, (detail: string) => {
      Logger.warn('Cover', `netease album parse failed: ${detail}`);
    });
    if (albumSongId.length === 0) {
      Logger.info('Cover', `album miss: ${collection}`);
      this.albumMisses.add(key);
      return undefined;
    }
    const data: ArrayBuffer | undefined = await this.coverOfSong(albumSongId);
    if (data === undefined) {
      return undefined;
    }
    this.albumCovers.set(key, data);
    Logger.info('Cover', `album hit: ${collection}`);
    return data;
  }

  /** QQ 音乐：搜索匹配歌曲，解析 albummid，下载专辑封面。 */
  private async fetchQqCover(title: string, artist: string, durationSec: number): Promise<ArrayBuffer | undefined> {
    if (!await this.waitQq()) {
      return undefined;
    }
    const keywords: string = `${title.trim()} ${artist.trim()}`.trim();
    const searchText: string = await this.getText(buildQqSearchUrl(keywords), QQ_HEADERS, false);
    if (searchText.length === 0) {
      this.qqBlockedUntil = Date.now() + QQ_BACKOFF_MS;
      Logger.warn('Cover', 'qq unavailable, cooling down');
      return undefined;
    }
    const albumMid: string = parseQqAlbumMid(searchText, title, artist, durationSec, (detail: string) => {
      Logger.warn('Cover', `qq search parse failed: ${detail}`);
    });
    if (albumMid.length === 0) {
      return undefined;
    }
    return await this.getBinary(buildQqCoverUrl(albumMid), QQ_IMAGE_HEADERS);
  }

  /** iTunes：搜索匹配歌曲，取 artworkUrl100 并升级到 600x600。 */
  private async fetchItunesCover(title: string, artist: string, durationSec: number): Promise<ArrayBuffer | undefined> {
    if (!await this.waitItunes()) {
      return undefined;
    }
    const searchText: string = await this.getText(buildItunesSearchUrl(title, artist), ITUNES_HEADERS, false);
    if (searchText.length === 0) {
      this.itunesBlockedUntil = Date.now() + ITUNES_BACKOFF_MS;
      Logger.warn('Cover', 'itunes unavailable, cooling down');
      return undefined;
    }
    const coverUrl: string = parseItunesCoverUrl(searchText, title, artist, durationSec,
      (detail: string) => {
        Logger.warn('Cover', `itunes search parse failed: ${detail}`);
      });
    if (coverUrl.length === 0) {
      return undefined;
    }
    return await this.getBinary(coverUrl, ITUNES_IMAGE_HEADERS);
  }

  private async getText(url: string, headers: Record<string, string>, checkRateLimit: boolean): Promise<string> {
    const request: http.HttpRequest = http.createHttp();
    try {
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        header: headers,
        connectTimeout: REQUEST_TIMEOUT_MS,
        readTimeout: REQUEST_TIMEOUT_MS,
        expectDataType: http.HttpDataType.STRING
      };
      const response: http.HttpResponse = await request.request(url, options);
      if (response.responseCode === 200 && typeof response.result === 'string') {
        const text: string = response.result as string;
        if (checkRateLimit && isApiRejected(text)) {
          Logger.warn('Cover', 'rate limited');
          this.rateLimited = true;
          return '';
        }
        return text;
      }
      Logger.warn('Cover', `http ${response.responseCode}`);
      return '';
    } catch (err) {
      Logger.warn('Cover', `request failed: ${(err as BusinessError).message}`);
      return '';
    } finally {
      request.destroy();
    }
  }

  private async getBinary(url: string, headers: Record<string, string>): Promise<ArrayBuffer | undefined> {
    const request: http.HttpRequest = http.createHttp();
    try {
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        header: headers,
        connectTimeout: REQUEST_TIMEOUT_MS,
        readTimeout: REQUEST_TIMEOUT_MS,
        expectDataType: http.HttpDataType.ARRAY_BUFFER
      };
      const response: http.HttpResponse = await request.request(url, options);
      if (response.responseCode === 200 && response.result instanceof ArrayBuffer) {
        const data: ArrayBuffer = response.result as ArrayBuffer;
        if (data.byteLength > 0 && CoverService.isImageData(data)) {
          return data;
        }
        Logger.warn('Cover', 'downloaded data is not a supported image');
        return undefined;
      }
      Logger.warn('Cover', `image http ${response.responseCode}`);
      return undefined;
    } catch (err) {
      Logger.warn('Cover', `image download failed: ${(err as BusinessError).message}`);
      return undefined;
    } finally {
      request.destroy();
    }
  }

  /** 校验 JPEG/PNG/GIF/WebP 魔数，避免把 HTML/JSON 错误页当封面缓存。 */
  private static isImageData(data: ArrayBuffer): boolean {
    const bytes: Uint8Array = new Uint8Array(data);
    if (bytes.length < 4) {
      return false;
    }
    if (bytes[0] === 0xFF && bytes[1] === 0xD8 && bytes[2] === 0xFF) {
      return true;
    }
    if (bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4E && bytes[3] === 0x47) {
      return true;
    }
    if (bytes[0] === 0x47 && bytes[1] === 0x49 && bytes[2] === 0x46) {
      return true;
    }
    if (bytes[0] === 0x52 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x46) {
      return true;
    }
    return false;
  }
}
