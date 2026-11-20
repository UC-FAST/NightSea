import { i18n } from '@kit.LocalizationKit';

/**
 * 中文转拼音，用于首字母索引与拼音搜索。
 *
 * Transliterator 不可用时降级为「原文小写」：
 * 中文首字母会归入 #，搜索仍可按原文匹配，不会阻断列表渲染。
 */
const RAW_CACHE_LIMIT: number = 4000;

export class PinyinHelper {
  private static trans: i18n.Transliterator | undefined = undefined;
  private static inited: boolean = false;
  private static rawCache: Map<string, string> = new Map<string, string>();

  private static init(): void {
    if (PinyinHelper.inited) {
      return;
    }
    PinyinHelper.inited = true;
    try {
      // Latin-Ascii 去掉声调，输出 zhong guo 形式
      PinyinHelper.trans = i18n.Transliterator.getInstance('Any-Latn;Latin-Ascii');
    } catch (err) {
      try {
        PinyinHelper.trans = i18n.Transliterator.getInstance('Any-Latn');
      } catch (err2) {
        PinyinHelper.trans = undefined;
      }
    }
  }

  /** 去掉拼音声调符号（Any-Latn 在部分设备上仍会输出 zhōng）。 */
  private static stripMarks(text: string): string {
    try {
      const normalized: string = text.normalize('NFD');
      let out: string = '';
      for (let i = 0; i < normalized.length; i++) {
        const code: number = normalized.charCodeAt(i);
        if (code >= 0x0300 && code <= 0x036f) {
          continue;
        }
        out += normalized.charAt(i);
      }
      return out;
    } catch (err) {
      return text;
    }
  }

  /** 带音节空格的拉丁化文本，如「晴天」→ qing tian。 */
  private static raw(text: string): string {
    if (text.length === 0) {
      return '';
    }
    const cached: string | undefined = PinyinHelper.rawCache.get(text);
    if (cached !== undefined) {
      return cached;
    }
    PinyinHelper.init();
    let result: string = text.toLowerCase();
    const trans: i18n.Transliterator | undefined = PinyinHelper.trans;
    if (trans !== undefined) {
      try {
        result = PinyinHelper.stripMarks(trans.transform(text).toLowerCase());
      } catch (err) {
        result = text.toLowerCase();
      }
    }
    if (PinyinHelper.rawCache.size > RAW_CACHE_LIMIT) {
      PinyinHelper.rawCache.clear();
    }
    PinyinHelper.rawCache.set(text, result);
    return result;
  }

  /** 连续小写拼音，如「晴天」→ qingtian。 */
  static latin(text: string): string {
    const raw: string = PinyinHelper.raw(text);
    let out: string = '';
    for (let i = 0; i < raw.length; i++) {
      const ch: string = raw.charAt(i);
      if ((ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9')) {
        out += ch;
      }
    }
    return out;
  }

  /** 首字母，非 A-Z 归入 #。 */
  static initial(text: string): string {
    const latin: string = PinyinHelper.latin(text);
    if (latin.length === 0) {
      return '#';
    }
    const ch: string = latin.charAt(0).toUpperCase();
    if (ch >= 'A' && ch <= 'Z') {
      return ch;
    }
    return '#';
  }

  /** 每个音节的首字母，如「晴天」→ qt。 */
  static initials(text: string): string {
    const raw: string = PinyinHelper.raw(text);
    let out: string = '';
    let atStart: boolean = true;
    for (let i = 0; i < raw.length; i++) {
      const ch: string = raw.charAt(i);
      const isLetter: boolean = (ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9');
      if (isLetter) {
        if (atStart) {
          out += ch;
        }
        atStart = false;
      } else {
        atStart = true;
      }
    }
    return out;
  }

  /** 原文、全拼、首字母任一命中即视为匹配。 */
  static matches(text: string, query: string): boolean {
    const q: string = PinyinHelper.normalize(query);
    if (q.length === 0) {
      return true;
    }
    if (text.toLowerCase().indexOf(q) >= 0) {
      return true;
    }
    if (PinyinHelper.latin(text).indexOf(q) >= 0) {
      return true;
    }
    return PinyinHelper.initials(text).indexOf(q) >= 0;
  }

  private static normalize(text: string): string {
    const lower: string = text.trim().toLowerCase();
    let out: string = '';
    for (let i = 0; i < lower.length; i++) {
      const ch: string = lower.charAt(i);
      if (ch !== ' ') {
        out += ch;
      }
    }
    return out;
  }
}
