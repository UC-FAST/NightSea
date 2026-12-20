import { http } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { delay } from '../common/Delay';
import { NETWORK_RETRY_DELAY_MS } from '../common/NetworkTiming';
import { buildLyricUrl, buildSearchUrl, isApiRejected, LyricsApi, parseLyricRomaji, parseLyricText,
  parseLyricTranslation, parseSongId } from '../common/LyricsApi';
import { buildLrclibSearchUrl, LrclibApi, parseLrclibLyrics } from '../common/LrclibApi';
import { buildQqLyricUrl, buildQqMusicuBody, buildQqMusicuUrl, buildQqSearchUrl, parseQqMusicuLyrics,
  parseQqLyricBundle, parseQqSongMid, QQ_JSON_HEADERS, QQ_MUSICU_HEADERS, QqLyricBundle }
  from '../common/QqLyricsApi';
import { isQqQrcHex } from '../common/QqQrcCodec';
import { decodeQqEncryptedRoma } from '../common/QqQrcDecrypt';
import { artistVariants, titleVariants } from '../common/LyricsQuery';
import { hasTimedLyrics, isInstrumentalLyrics, mergeLyricsRomaji, mergeLyricsTranslation } from '../model/Lyrics';
import { MS_PER_SECOND } from '../common/Constants';

const MIN_TIMEOUT_MS: number = 1000;
const MIN_SEARCH_TIMEOUT_MS: number = 2000;

/** 歌词查询结果：区分「没找到」与「网络失败」，并记录命中的歌词源。 */
export class OnlineLyricsResult {
  content: string;
  networkFailed: boolean;
  source: string;
  /** 请求被新一轮检索/清缓存取消；调用方不得把空结果记为“无歌词”。 */
  cancelled: boolean;

  constructor(content: string, networkFailed: boolean, source: string = '', cancelled: boolean = false) {
    this.content = content;
    this.networkFailed = networkFailed;
    this.source = source;
    this.cancelled = cancelled;
  }
}

class FetchResult {
  text: string;
  failed: boolean;

  constructor(text: string, failed: boolean) {
    this.text = text;
    this.failed = failed;
  }
}

/** 单个歌词源的结果：failed=网络/限流失败，definitive=源明确返回了无匹配。 */
class SourceResult {
  content: string;
  failed: boolean;
  definitive: boolean;

  constructor(content: string, failed: boolean, definitive: boolean) {
    this.content = content;
    this.failed = failed;
    this.definitive = definitive;
  }
}

class LyricsQuery {
  title: string;
  artist: string;

  constructor(title: string, artist: string) {
    this.title = title;
    this.artist = artist;
  }
}

const NET_EASE_HEADERS: Record<string, string> = {
  'User-Agent': LyricsApi.USER_AGENT,
  'Referer': LyricsApi.REFERER,
  'Accept': 'application/json'
};

const LRCLIB_HEADERS: Record<string, string> = {
  'User-Agent': LrclibApi.USER_AGENT,
  'Accept': 'application/json'
};

/**
 * 在线歌词：只上传「歌名 + 歌手」用于检索，不上传音频或任何用户信息。
 *
 * 三个源并发查询；优先采用带时间码的歌词，多个源都有时间码时按
 * 网易云 -> QQ 音乐 -> LRCLIB 的优先级取结果；全部源都没有时间码时，
 * 才按同样优先级回退到无时间码歌词，最后回退到纯音乐占位。
 * 总预算 12s，源级超时 6~8s，切歌/取消时通过 generation 作废在途请求。
 * 失败返回空结果，由上层降级为「暂无歌词」，不阻断播放。
 */
export class OnlineLyricsService {
  private static readonly instance: OnlineLyricsService = new OnlineLyricsService();

  static getInstance(): OnlineLyricsService {
    return OnlineLyricsService.instance;
  }

  private static readonly TOTAL_BUDGET_MS: number = 12000;

  /** 并发请求集合：cancel() 时需要一次性销毁全部在途请求。 */
  private requests: http.HttpRequest[] = [];
  private generation: number = 0;

  async search(title: string, artist: string, durationMs: number = 0): Promise<OnlineLyricsResult> {
    const generation: number = ++this.generation;
    // 新一轮检索开始前，先销毁上一轮残留的请求，避免并发叠加。
    this.destroyRequests();
    const deadline: number = Date.now() + OnlineLyricsService.TOTAL_BUDGET_MS;
    const queries: LyricsQuery[] = this.buildQueries(title, artist);
    let anyDefinitive: boolean = false;
    let anyFailure: boolean = false;
    /** 纯音乐结果按优先级保留：更低优先级找到详细歌词时优先使用详细歌词。 */
    let instrumental: SourceResult | undefined = undefined;
    let instrumentalSource: string = '';
    /** 无时间码结果按优先级保留：仅当所有源都没有带时间码歌词时才使用。 */
    let untimed: SourceResult | undefined = undefined;
    let untimedSource: string = '';

    // 三个源同时发起，但按优先级依次等待结果：高优先级命中后立即取消低优先级请求。
    const neteaseTask: Promise<SourceResult> = this.searchNetease(queries, durationMs, generation, deadline)
      .catch((err: BusinessError) => {
        Logger.warn('Lyrics', `netease task failed: ${err.message}`);
        return new SourceResult('', true, false);
      });
    const qqTask: Promise<SourceResult> = this.searchQq(queries, durationMs, generation, deadline)
      .catch((err: BusinessError) => {
        Logger.warn('Lyrics', `qq task failed: ${err.message}`);
        return new SourceResult('', true, false);
      });
    const lrclibTask: Promise<SourceResult> = this.searchLrclib(queries, durationMs, generation, deadline)
      .catch((err: BusinessError) => {
        Logger.warn('Lyrics', `lrclib task failed: ${err.message}`);
        return new SourceResult('', true, false);
      });

    const netease: SourceResult = await neteaseTask;
    if (generation !== this.generation) {
      return new OnlineLyricsResult('', false, '', true);
    }
    if (netease.content.length > 0) {
      if (!isInstrumentalLyrics(netease.content)) {
        if (hasTimedLyrics(netease.content)) {
          this.cancel();
          Logger.info('Lyrics', 'selected source: netease (timed)');
          return new OnlineLyricsResult(netease.content, false, 'netease');
        }
        if (untimed === undefined) {
          untimed = netease;
          untimedSource = 'netease';
        }
        Logger.info('Lyrics', 'netease untimed, waiting for timed sources');
      } else {
        instrumental = netease;
        instrumentalSource = 'netease';
        Logger.info('Lyrics', 'netease instrumental, trying lower priority sources');
      }
    }
    anyDefinitive = anyDefinitive || netease.definitive;
    anyFailure = anyFailure || netease.failed;

    const qq: SourceResult = await qqTask;
    if (generation !== this.generation) {
      return new OnlineLyricsResult('', false, '', true);
    }
    if (qq.content.length > 0) {
      if (!isInstrumentalLyrics(qq.content)) {
        if (hasTimedLyrics(qq.content)) {
          this.cancel();
          Logger.info('Lyrics', 'selected source: qq (timed)');
          return new OnlineLyricsResult(qq.content, false, 'qq');
        }
        if (untimed === undefined) {
          untimed = qq;
          untimedSource = 'qq';
        }
        Logger.info('Lyrics', 'qq untimed, waiting for timed sources');
      } else {
        if (instrumental === undefined) {
          instrumental = qq;
          instrumentalSource = 'qq';
        }
        Logger.info('Lyrics', 'qq instrumental, trying lower priority sources');
      }
    }
    anyDefinitive = anyDefinitive || qq.definitive;
    anyFailure = anyFailure || qq.failed;

    const lrclib: SourceResult = await lrclibTask;
    if (generation !== this.generation) {
      return new OnlineLyricsResult('', false, '', true);
    }
    if (lrclib.content.length > 0) {
      if (!isInstrumentalLyrics(lrclib.content)) {
        if (hasTimedLyrics(lrclib.content)) {
          Logger.info('Lyrics', 'selected source: lrclib (timed)');
          return new OnlineLyricsResult(lrclib.content, false, 'lrclib');
        }
        if (untimed === undefined) {
          untimed = lrclib;
          untimedSource = 'lrclib';
        }
        Logger.info('Lyrics', 'lrclib untimed');
      } else {
        if (instrumental === undefined) {
          instrumental = lrclib;
          instrumentalSource = 'lrclib';
        }
        Logger.info('Lyrics', 'lrclib instrumental');
      }
    }
    anyDefinitive = anyDefinitive || lrclib.definitive;
    anyFailure = anyFailure || lrclib.failed;

    if (untimed !== undefined) {
      Logger.info('Lyrics', `selected source: ${untimedSource} (untimed)`);
      return new OnlineLyricsResult(untimed.content, false, untimedSource);
    }

    if (instrumental !== undefined) {
      Logger.info('Lyrics', `selected source: ${instrumentalSource} (instrumental)`);
      return new OnlineLyricsResult(instrumental.content, false, instrumentalSource);
    }

    const networkFailed: boolean = anyFailure && !anyDefinitive;
    Logger.info('Lyrics', `all sources miss, networkFailed=${networkFailed}`);
    return new OnlineLyricsResult('', networkFailed);
  }

  /**
   * 用户手动指定单个歌词源检索。
   * source: netease | qq | lrclib；纯音乐占位与无匹配都按未找到处理。
   */
  async searchSource(source: string, title: string, artist: string,
    durationMs: number = 0): Promise<OnlineLyricsResult> {
    const generation: number = ++this.generation;
    this.destroyRequests();
    const deadline: number = Date.now() + OnlineLyricsService.TOTAL_BUDGET_MS;
    const queries: LyricsQuery[] = this.buildQueries(title, artist);
    let result: SourceResult;
    if (source === 'netease') {
      result = await this.searchNetease(queries, durationMs, generation, deadline);
    } else if (source === 'lrclib') {
      result = await this.searchLrclib(queries, durationMs, generation, deadline);
    } else if (source === 'qq') {
      result = await this.searchQq(queries, durationMs, generation, deadline);
    } else {
      return new OnlineLyricsResult('', false);
    }
    if (generation !== this.generation) {
      return new OnlineLyricsResult('', false, '', true);
    }
    if (result.content.length > 0 && !isInstrumentalLyrics(result.content)) {
      Logger.info('Lyrics', `manual source hit: ${source}`);
      return new OnlineLyricsResult(result.content, false, source);
    }
    const networkFailed: boolean = result.content.length === 0 && result.failed && !result.definitive;
    Logger.info('Lyrics', `manual source miss: ${source}, networkFailed=${networkFailed}`);
    return new OnlineLyricsResult('', networkFailed);
  }

  private remaining(deadline: number, desired: number): number {
    const left: number = deadline - Date.now();
    if (left <= 0) {
      return 0;
    }
    return left < desired ? left : desired;
  }

  private durationSec(durationMs: number): number {
    return durationMs > 0 ? Math.round(durationMs / MS_PER_SECOND) : 0;
  }

  /** 原文查询优先，再追加一条归一化查询（去掉 Live/Remastered 等后缀、取首位歌手）。 */
  private buildQueries(title: string, artist: string): LyricsQuery[] {
    const queries: LyricsQuery[] = [];
    const primaryTitle: string = title.trim();
    const primaryArtist: string = artist.trim();
    queries.push(new LyricsQuery(primaryTitle, primaryArtist));

    const titles: string[] = titleVariants(title);
    const artists: string[] = artistVariants(artist);
    const altTitle: string = titles.length > 1 ? titles[1] : primaryTitle;
    const altArtist: string = artists.length > 1 ? artists[1] : primaryArtist;
    if (altTitle !== primaryTitle || altArtist !== primaryArtist) {
      queries.push(new LyricsQuery(altTitle, altArtist));
    }
    return queries;
  }

  private async searchNetease(queries: LyricsQuery[], durationMs: number,
    generation: number, deadline: number): Promise<SourceResult> {
    const durationSec: number = this.durationSec(durationMs);
    let failed: boolean = false;
    let definitive: boolean = false;
    let songId: string = '';
    for (let i = 0; i < queries.length; i++) {
      const timeout: number = this.remaining(deadline, 8000);
      if (timeout < MIN_TIMEOUT_MS) {
        failed = true;
        break;
      }
      const searchUrl: string = buildSearchUrl(queries[i].title, queries[i].artist);
      const search: FetchResult = await this.get(searchUrl, generation, timeout, 1, NET_EASE_HEADERS, true);
      if (generation !== this.generation) {
        return new SourceResult('', false, false);
      }
      if (search.failed) {
        failed = true;
        continue;
      }
      songId = parseSongId(search.text, queries[i].title, queries[i].artist, durationSec,
        (detail: string) => {
          Logger.warn('Lyrics', `netease search parse failed: ${detail}`);
        });
      if (songId.length > 0) {
        break;
      }
      definitive = true;
    }
    if (songId.length === 0) {
      Logger.info('Lyrics', 'netease miss');
      return new SourceResult('', failed, definitive);
    }

    const timeout: number = this.remaining(deadline, 6000);
    if (timeout < MIN_TIMEOUT_MS) {
      return new SourceResult('', true, false);
    }
    const lyric: FetchResult = await this.get(buildLyricUrl(songId), generation, timeout, 0, NET_EASE_HEADERS, true);
    if (generation !== this.generation) {
      return new SourceResult('', false, false);
    }
    if (lyric.failed) {
      return new SourceResult('', true, false);
    }
    const text: string = parseLyricText(lyric.text, (detail: string) => {
      Logger.warn('Lyrics', `netease lyric parse failed: ${detail}`);
    });
    if (text.length === 0) {
      Logger.info('Lyrics', 'netease miss');
      return new SourceResult('', false, true);
    }
    const translation: string = parseLyricTranslation(lyric.text, (detail: string) => {
      Logger.warn('Lyrics', `netease translation parse failed: ${detail}`);
    });
    const romaji: string = parseLyricRomaji(lyric.text, (detail: string) => {
      Logger.warn('Lyrics', `netease romaji parse failed: ${detail}`);
    });
    let content: string = mergeLyricsTranslation(text, translation);
    content = mergeLyricsRomaji(content, romaji);
    Logger.info('Lyrics', `netease hit translated=${translation.length > 0} romaji=${romaji.length > 0}`);
    return new SourceResult(content, false, true);
  }

  private async searchLrclib(queries: LyricsQuery[], durationMs: number,
    generation: number, deadline: number): Promise<SourceResult> {
    const durationSec: number = this.durationSec(durationMs);
    let failed: boolean = false;
    let definitive: boolean = false;
    let lastUrl: string = '';
    for (let i = 0; i < queries.length; i++) {
      const timeout: number = this.remaining(deadline, 6000);
      if (timeout < MIN_TIMEOUT_MS) {
        failed = true;
        break;
      }
      const url: string = buildLrclibSearchUrl(queries[i].title, queries[i].artist);
      if (url === lastUrl) {
        continue;
      }
      lastUrl = url;
      const response: FetchResult = await this.get(url, generation, timeout, 0, LRCLIB_HEADERS, false);
      if (generation !== this.generation) {
        return new SourceResult('', false, false);
      }
      if (response.failed) {
        failed = true;
        continue;
      }
      const text: string = parseLrclibLyrics(response.text, queries[i].title, queries[i].artist, durationSec,
        (detail: string) => {
          Logger.warn('Lyrics', `lrclib parse failed: ${detail}`);
        });
      if (text.length > 0) {
        Logger.info('Lyrics', 'lrclib hit');
        return new SourceResult(text, false, true);
      }
      definitive = true;
      Logger.info('Lyrics', 'lrclib miss');
    }
    Logger.info('Lyrics', `lrclib no result, failed=${failed}`);
    return new SourceResult('', failed, definitive);
  }

  private async searchQq(queries: LyricsQuery[], durationMs: number,
    generation: number, deadline: number): Promise<SourceResult> {
    const durationSec: number = this.durationSec(durationMs);
    let failed: boolean = false;
    let definitive: boolean = false;
    let lastUrl: string = '';
    for (let i = 0; i < queries.length; i++) {
      const searchTimeout: number = this.remaining(deadline, 6000);
      if (searchTimeout < MIN_TIMEOUT_MS) {
        failed = true;
        break;
      }
      const keywords: string = `${queries[i].title} ${queries[i].artist}`.trim();
      const searchUrl: string = buildQqSearchUrl(keywords);
      if (searchUrl === lastUrl) {
        continue;
      }
      lastUrl = searchUrl;
      const search: FetchResult = await this.get(searchUrl, generation, searchTimeout, 0, QQ_JSON_HEADERS, false);
      if (generation !== this.generation) {
        return new SourceResult('', false, false);
      }
      if (search.failed) {
        failed = true;
        continue;
      }
      const songMid: string = parseQqSongMid(search.text, queries[i].title, queries[i].artist, durationSec,
        (detail: string) => {
          Logger.warn('Lyrics', `qq search parse failed: ${detail}`);
        });
      if (songMid.length === 0) {
        definitive = true;
        continue;
      }

      let bundle: QqLyricBundle = new QqLyricBundle();
      let source: string = '';
      const musicuTimeout: number = this.remaining(deadline, 4000);
      if (musicuTimeout >= MIN_TIMEOUT_MS) {
        const musicu: FetchResult = await this.postJson(buildQqMusicuUrl(), buildQqMusicuBody(songMid),
          generation, musicuTimeout, QQ_MUSICU_HEADERS);
        if (generation !== this.generation) {
          return new SourceResult('', false, false);
        }
        if (musicu.failed) {
          failed = true;
        } else {
          bundle = parseQqMusicuLyrics(musicu.text, (detail: string) => {
            Logger.warn('Lyrics', `qq musicu parse failed: ${detail}`);
          });
          await this.resolveQqRoma(bundle);
          if (generation !== this.generation) {
            return new SourceResult('', false, false);
          }
          Logger.info('Lyrics',
            `qq musicu lyric=${bundle.lyric.length} trans=${bundle.trans.length} roma=${bundle.roma.length}`);
          if (bundle.lyric.length > 0) {
            source = 'musicu';
          }
        }
      } else {
        failed = true;
      }

      if (bundle.lyric.length === 0) {
        const fallbackTimeout: number = this.remaining(deadline, 4000);
        if (fallbackTimeout < MIN_TIMEOUT_MS) {
          failed = true;
          continue;
        }
        const lyric: FetchResult = await this.get(buildQqLyricUrl(songMid), generation, fallbackTimeout, 0,
          QQ_JSON_HEADERS, false);
        if (generation !== this.generation) {
          return new SourceResult('', false, false);
        }
        if (lyric.failed) {
          failed = true;
          continue;
        }
        bundle = parseQqLyricBundle(lyric.text, (detail: string) => {
          Logger.warn('Lyrics', `qq lyric parse failed: ${detail}`);
        });
        await this.resolveQqRoma(bundle);
        if (generation !== this.generation) {
          return new SourceResult('', false, false);
        }
        Logger.info('Lyrics',
          `qq fcg lyric=${bundle.lyric.length} trans=${bundle.trans.length} roma=${bundle.roma.length}`);
        if (bundle.lyric.length > 0) {
          source = 'fcg';
        }
      }

      if (bundle.lyric.length > 0) {
        let content: string = mergeLyricsTranslation(bundle.lyric, bundle.trans);
        content = mergeLyricsRomaji(content, bundle.roma);
        Logger.info('Lyrics',
          `qq hit source=${source} translated=${bundle.trans.length > 0} romaji=${bundle.roma.length > 0}`);
        return new SourceResult(content, false, true);
      }
      definitive = true;
      Logger.info('Lyrics', 'qq miss');
    }
    Logger.info('Lyrics', `qq no result, failed=${failed}`);
    return new SourceResult('', failed, definitive);
  }

  private async get(url: string, generation: number, timeoutMs: number, retries: number,
    headers: Record<string, string>, checkRateLimit: boolean): Promise<FetchResult> {
    if (timeoutMs <= 0) {
      return new FetchResult('', true);
    }
    let failed: boolean = false;
    for (let attempt = 0; attempt <= retries; attempt++) {
      if (generation !== this.generation) {
        return new FetchResult('', false);
      }
      if (attempt > 0) {
        if (timeoutMs < MIN_SEARCH_TIMEOUT_MS) {
          break;
        }
        await delay(NETWORK_RETRY_DELAY_MS);
        if (generation !== this.generation) {
          return new FetchResult('', false);
        }
      }
      const request: http.HttpRequest = http.createHttp();
      this.requests.push(request);
      try {
        const options: http.HttpRequestOptions = {
          method: http.RequestMethod.GET,
          header: headers,
          connectTimeout: timeoutMs,
          readTimeout: timeoutMs,
          expectDataType: http.HttpDataType.STRING
        };
        const response: http.HttpResponse = await request.request(url, options);
        if (response.responseCode === 200 && typeof response.result === 'string') {
          const text: string = response.result as string;
          if (checkRateLimit && isApiRejected(text)) {
            // 网易云限流：退避后重试一次，仍失败则按网络异常上报，避免误判为「暂无歌词」
            Logger.warn('Lyrics', 'netease rate limited, backing off');
            failed = true;
            continue;
          }
          return new FetchResult(text, false);
        }
        Logger.warn('Lyrics', `http ${response.responseCode}`);
        failed = true;
      } catch (err) {
        // cancel() 会主动销毁低优先级请求，此时报错属于预期取消，不写 warning。
        if (generation === this.generation) {
          Logger.warn('Lyrics', `request failed: ${(err as BusinessError).message}`);
        }
        failed = true;
      } finally {
        try {
          request.destroy();
        } catch (destroyErr) {
          if (generation === this.generation) {
            Logger.warn('Lyrics', `destroy failed: ${(destroyErr as BusinessError).message}`);
          }
        }
        const index: number = this.requests.indexOf(request);
        if (index >= 0) {
          this.requests.splice(index, 1);
        }
      }
    }
    return new FetchResult('', failed);
  }

  /** QQ 罗马音若为加密 QRC 十六进制串，则解密并转成标准 LRC；失败时清空。 */
  private async resolveQqRoma(bundle: QqLyricBundle): Promise<void> {
    if (bundle.lyric.length === 0 || !isQqQrcHex(bundle.roma)) {
      return;
    }
    const rawLength: number = bundle.roma.length;
    const decoded: string = await decodeQqEncryptedRoma(bundle.roma);
    if (decoded.length > 0) {
      bundle.roma = decoded;
    } else {
      Logger.warn('Lyrics', `qq roma decode failed raw=${rawLength}`);
      bundle.roma = '';
    }
  }

  /** POST JSON 请求（musicu.fcg 歌词接口）；与 get 共用请求跟踪/取消/超时语义。 */
  private async postJson(url: string, body: string, generation: number, timeoutMs: number,
    headers: Record<string, string>): Promise<FetchResult> {
    if (timeoutMs <= 0) {
      return new FetchResult('', true);
    }
    if (generation !== this.generation) {
      return new FetchResult('', false);
    }
    const request: http.HttpRequest = http.createHttp();
    this.requests.push(request);
    try {
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.POST,
        header: headers,
        extraData: body,
        connectTimeout: timeoutMs,
        readTimeout: timeoutMs,
        expectDataType: http.HttpDataType.STRING
      };
      const response: http.HttpResponse = await request.request(url, options);
      if (response.responseCode === 200 && typeof response.result === 'string') {
        return new FetchResult(response.result as string, false);
      }
      Logger.warn('Lyrics', `http ${response.responseCode}`);
      return new FetchResult('', true);
    } catch (err) {
      // cancel() 会主动销毁低优先级请求，此时报错属于预期取消，不写 warning。
      if (generation === this.generation) {
        Logger.warn('Lyrics', `request failed: ${(err as BusinessError).message}`);
      }
      return new FetchResult('', true);
    } finally {
      try {
        request.destroy();
      } catch (destroyErr) {
        if (generation === this.generation) {
          Logger.warn('Lyrics', `destroy failed: ${(destroyErr as BusinessError).message}`);
        }
      }
      const index: number = this.requests.indexOf(request);
      if (index >= 0) {
        this.requests.splice(index, 1);
      }
    }
  }

  /** 销毁当前所有在途请求，不改变 generation。 */
  private destroyRequests(): void {
    const pending: http.HttpRequest[] = this.requests;
    this.requests = [];
    for (let i = 0; i < pending.length; i++) {
      try {
        pending[i].destroy();
      } catch (err) {
        Logger.warn('Lyrics', `destroy failed: ${(err as BusinessError).message}`);
      }
    }
  }

  /** 取消未完成的请求（页面销毁 / 切歌时调用）。 */
  cancel(): void {
    this.generation++;
    this.destroyRequests();
  }

  /** 释放资源（ViewModel 销毁时调用）。 */
  release(): void {
    this.cancel();
  }
}
