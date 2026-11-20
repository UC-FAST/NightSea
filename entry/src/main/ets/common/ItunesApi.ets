/**
 * 封面备用源：iTunes Search API（公开接口，无需密钥）。
 *
 *   GET {BASE}/search?term=<歌名 歌手>&entity=song&limit=10&country=US
 *   -> { resultCount, results: [ { trackName, artistName, artworkUrl100, trackTimeMillis } ] }
 *
 * 只上传「歌名 + 歌手」用于检索，不上传音频或任何用户信息。
 * iTunes 的 artworkUrl100 默认是 100x100，替换尺寸段后可取 600x600。
 */
import { containsText, isUnknownArtist, normalizeText } from './LyricsQuery';

export class ItunesApi {
  static readonly BASE: string = 'https://itunes.apple.com';
  static readonly SEARCH_PATH: string = '/search';
  static readonly LIMIT: number = 10;
  static readonly COUNTRY: string = 'US';
  static readonly USER_AGENT: string =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36';
}

class ItunesResult {
  trackName?: string;
  artistName?: string;
  artworkUrl100?: string;
  trackTimeMillis?: number;
}

class ItunesRoot {
  results?: ItunesResult[];
}

export function buildItunesSearchUrl(title: string, artist: string): string {
  const artistText: string = isUnknownArtist(artist) ? '' : artist.trim();
  const keywords: string = `${title.trim()} ${artistText}`.trim();
  return `${ItunesApi.BASE}${ItunesApi.SEARCH_PATH}?term=${encodeURIComponent(keywords)}` +
    `&entity=song&limit=${ItunesApi.LIMIT}&country=${ItunesApi.COUNTRY}`;
}

/** 从 iTunes 搜索结果中挑最匹配的一首，返回 600x600 封面地址；找不到返回空串。 */
export function parseItunesCoverUrl(json: string, title: string, artist: string, durationSec: number): string {
  try {
    const root: ItunesRoot = JSON.parse(json) as ItunesRoot;
    const results: ItunesResult[] = root.results !== undefined ? root.results : [];
    let bestUrl: string = '';
    let bestScore: number = -1;
    for (let i = 0; i < results.length; i++) {
      const result: ItunesResult = results[i];
      const trackName: string = result.trackName !== undefined ? result.trackName : '';
      if (!containsText(normalizeText(trackName), normalizeText(title))) {
        continue;
      }
      let score: number = 20;
      if (result.artistName !== undefined && !isUnknownArtist(artist)) {
        if (containsText(normalizeText(result.artistName), normalizeText(artist))) {
          score += 20;
        }
      }
      if (durationSec > 0 && result.trackTimeMillis !== undefined && result.trackTimeMillis > 0) {
        const diff: number = Math.abs(Math.round(result.trackTimeMillis / 1000) - durationSec);
        if (diff <= 2) {
          score += 30;
        } else if (diff <= 5) {
          score += 15;
        } else if (diff <= 10) {
          score += 5;
        } else if (diff > 30) {
          score -= 20;
        }
      }
      const artwork: string = result.artworkUrl100 !== undefined ? result.artworkUrl100 : '';
      if (artwork.length > 0 && score > bestScore) {
        bestScore = score;
        bestUrl = artwork;
      }
    }
    if (bestUrl.length === 0) {
      return '';
    }
    return bestUrl.split('100x100bb').join('600x600bb');
  } catch (err) {
    return '';
  }
}
