import { i18n } from '@kit.LocalizationKit';
import { BoundedStringCache } from './BoundedStringCache';

/**
 * 中文转拼音与繁简归一化，用于首字母索引、拼音搜索与简繁互搜。
 *
 * Transliterator 不可用时降级为「原文小写」：
 * 中文首字母会归入 #，搜索仍可按原文匹配，不会阻断列表渲染。
 * 繁简转换不可用时降级为原文，简繁互搜失效但原文/拼音搜索不受影响。
 */
const RAW_CACHE_LIMIT: number = 4000;
/** 繁简归一化缓存上限：覆盖常见曲库的歌名/歌手/专辑，避免搜索时反复翻译。 */
const SIMPLIFIED_CACHE_LIMIT: number = 8000;

/** 繁简转换器：把文本中的繁体字统一转为简体。 */
export type HanSimplifier = (text: string) => string;

/** 单字段匹配结果：tier 0..4；kind 为诊断标签（exact、prefix、substring、simplified-xxx、pinyin、initials、unordered、none）。 */
export class PinyinMatchInfo {
  tier: number = 0;
  kind: string = 'none';

  constructor(tier: number, kind: string) {
    this.tier = tier;
    this.kind = kind;
  }
}

/** 拼音/首字母串到传入文本下标的一一映射；逐字符对齐校验失败时对应串为空。 */
export class PinyinTextMap {
  latin: string = '';
  latinPositions: number[] = [];
  initials: string = '';
  initialsPositions: number[] = [];
}

export class PinyinHelper {
  private static trans: i18n.Transliterator | undefined = undefined;
  private static toSimplifiedTrans: i18n.Transliterator | undefined = undefined;
  private static inited: boolean = false;
  private static rawCache: BoundedStringCache = new BoundedStringCache(RAW_CACHE_LIMIT);
  /** 连续小写拼音缓存：搜索与排序会反复复用同一批标题。 */
  private static latinCache: BoundedStringCache = new BoundedStringCache(RAW_CACHE_LIMIT);
  /** 每音节首字母缓存。 */
  private static initialsCache: BoundedStringCache = new BoundedStringCache(RAW_CACHE_LIMIT);
  /** 繁体转简体缓存：搜索时文本与查询复用同一批结果。 */
  private static simplifiedCache: BoundedStringCache = new BoundedStringCache(SIMPLIFIED_CACHE_LIMIT);
  /** 仅单测注入的繁简转换桩；undefined 表示走系统 Transliterator。 */
  private static simplifierOverride: HanSimplifier | undefined = undefined;
  /** 最近一次搜索词归一化结果，避免逐首歌重复 trim/去空格。 */
  private static lastQueryRaw: string = '';
  private static lastQueryNormalized: string = '';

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
    PinyinHelper.initSimplifier();
  }

  /** 创建繁简转换器；失败时保持 undefined，搜索降级为原文匹配。 */
  private static initSimplifier(): void {
    try {
      PinyinHelper.toSimplifiedTrans = i18n.Transliterator.getInstance('Traditional-Simplified');
      return;
    } catch (err) {
      PinyinHelper.toSimplifiedTrans = undefined;
    }
    try {
      const ids: string[] = i18n.Transliterator.getAvailableIDs();
      for (let i = 0; i < ids.length; i++) {
        const id: string = ids[i];
        const traditionalIndex: number = id.indexOf('Traditional');
        const simplifiedIndex: number = id.indexOf('Simplified');
        if (traditionalIndex < 0 || simplifiedIndex <= traditionalIndex) {
          continue;
        }
        try {
          PinyinHelper.toSimplifiedTrans = i18n.Transliterator.getInstance(id);
          return;
        } catch (err2) {
          PinyinHelper.toSimplifiedTrans = undefined;
        }
      }
    } catch (err3) {
      PinyinHelper.toSimplifiedTrans = undefined;
    }
    PinyinHelper.toSimplifiedTrans = undefined;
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
        const transformed: string = PinyinHelper.stripMarks(trans.transform(text).toLowerCase());
        if (transformed.length > 0) {
          result = transformed;
        }
      } catch (err) {
        result = text.toLowerCase();
      }
    }
    PinyinHelper.rawCache.set(text, result);
    return result;
  }

  /** 连续小写拼音，如「晴天」→ qingtian。 */
  static latin(text: string): string {
    if (text.length === 0) {
      return '';
    }
    const cached: string | undefined = PinyinHelper.latinCache.get(text);
    if (cached !== undefined) {
      return cached;
    }
    const raw: string = PinyinHelper.raw(text);
    let out: string = '';
    for (let i = 0; i < raw.length; i++) {
      const ch: string = raw.charAt(i);
      if ((ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9')) {
        out += ch;
      }
    }
    PinyinHelper.latinCache.set(text, out);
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
    if (text.length === 0) {
      return '';
    }
    const cached: string | undefined = PinyinHelper.initialsCache.get(text);
    if (cached !== undefined) {
      return cached;
    }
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
    PinyinHelper.initialsCache.set(text, out);
    return out;
  }

  /** 是否 CJK 汉字码位（扩展 A / 基本区 / 兼容区）。 */
  static isHanChar(code: number): boolean {
    return (code >= 0x3400 && code <= 0x4dbf) || (code >= 0x4e00 && code <= 0x9fff) ||
      (code >= 0xf900 && code <= 0xfaff);
  }

  /** 判断文本是否含常用汉字；纯拉丁/数字文本无需繁简转换。 */
  private static hasHan(text: string): boolean {
    for (let i = 0; i < text.length; i++) {
      if (PinyinHelper.isHanChar(text.charCodeAt(i))) {
        return true;
      }
    }
    return false;
  }

  /** 是否全部为汉字（非空）；用于中文抽字匹配门槛。 */
  static isPureHan(text: string): boolean {
    if (text.length === 0) {
      return false;
    }
    for (let i = 0; i < text.length; i++) {
      if (!PinyinHelper.isHanChar(text.charCodeAt(i))) {
        return false;
      }
    }
    return true;
  }

  /** 繁体转简体（带缓存）；纯拉丁文本或转换不可用时原样返回。 */
  static simplified(text: string): string {
    if (text.length === 0 || !PinyinHelper.hasHan(text)) {
      return text;
    }
    const cached: string | undefined = PinyinHelper.simplifiedCache.get(text);
    if (cached !== undefined) {
      return cached;
    }
    let result: string = text;
    const override: HanSimplifier | undefined = PinyinHelper.simplifierOverride;
    if (override !== undefined) {
      try {
        const converted: string = override(text);
        if (converted.length > 0) {
          result = converted;
        }
      } catch (err) {
        result = text;
      }
    } else {
      PinyinHelper.init();
      const trans: i18n.Transliterator | undefined = PinyinHelper.toSimplifiedTrans;
      if (trans !== undefined) {
        try {
          const converted: string = trans.transform(text);
          if (converted.length > 0) {
            result = converted;
          }
        } catch (err) {
          result = text;
        }
      }
    }
    PinyinHelper.simplifiedCache.set(text, result);
    return result;
  }

  /** 仅单测使用：注入繁简转换桩；传 undefined 恢复系统 Transliterator 并清理相关缓存。 */
  static setSimplifierForTest(simplifier: HanSimplifier | undefined): void {
    PinyinHelper.simplifierOverride = simplifier;
    PinyinHelper.simplifiedCache.clear();
    PinyinHelper.lastQueryRaw = '';
    PinyinHelper.lastQueryNormalized = '';
  }

  /** 子串命中档位：完全匹配 4、前缀 3、其余子串 2（index 为首个命中下标）。 */
  private static tierOf(index: number, lowerText: string, normalizedQuery: string): number {
    if (index !== 0) {
      return 2;
    }
    return lowerText.length === normalizedQuery.length ? 4 : 3;
  }

  /** 无序抽字：query 的每个汉字（含重复次数）都必须在 text 中至少出现同样次数。 */
  private static isUnorderedHanMatch(text: string, query: string): boolean {
    const needed: Map<number, number> = new Map<number, number>();
    for (let i = 0; i < query.length; i++) {
      const code: number = query.charCodeAt(i);
      const count: number | undefined = needed.get(code);
      needed.set(code, count !== undefined ? count + 1 : 1);
    }
    for (let i = 0; i < text.length && needed.size > 0; i++) {
      const code: number = text.charCodeAt(i);
      const count: number | undefined = needed.get(code);
      if (count === undefined) {
        continue;
      }
      if (count <= 1) {
        needed.delete(code);
      } else {
        needed.set(code, count - 1);
      }
    }
    return needed.size === 0;
  }

  private static tierKind(tier: number): string {
    if (tier === 4) {
      return 'exact';
    }
    if (tier === 3) {
      return 'prefix';
    }
    return 'substring';
  }

  /** 单字段匹配详情：档位 + 命中方式诊断标签（查询已归一化且为简体）。 */
  static matchInfo(text: string, normalizedQuery: string): PinyinMatchInfo {
    if (normalizedQuery.length === 0 || text.length === 0) {
      return new PinyinMatchInfo(0, 'none');
    }
    const simplifiedText: string = PinyinHelper.simplified(text);
    const lowerText: string = text.toLowerCase();
    const rawIndex: number = lowerText.indexOf(normalizedQuery);
    if (rawIndex >= 0) {
      const tier: number = PinyinHelper.tierOf(rawIndex, lowerText, normalizedQuery);
      return new PinyinMatchInfo(tier, PinyinHelper.tierKind(tier));
    }
    const lowerSimplified: string = simplifiedText.toLowerCase();
    if (lowerSimplified !== lowerText) {
      const simplifiedIndex: number = lowerSimplified.indexOf(normalizedQuery);
      if (simplifiedIndex >= 0) {
        const tier: number = PinyinHelper.tierOf(simplifiedIndex, lowerSimplified, normalizedQuery);
        return new PinyinMatchInfo(tier, `simplified-${PinyinHelper.tierKind(tier)}`);
      }
    }
    if (PinyinHelper.latin(simplifiedText).indexOf(normalizedQuery) >= 0) {
      return new PinyinMatchInfo(1, 'pinyin');
    }
    if (PinyinHelper.initials(simplifiedText).indexOf(normalizedQuery) >= 0) {
      return new PinyinMatchInfo(1, 'initials');
    }
    if (normalizedQuery.length >= 2 && PinyinHelper.isPureHan(normalizedQuery) &&
      PinyinHelper.isUnorderedHanMatch(lowerSimplified, normalizedQuery)) {
      return new PinyinMatchInfo(1, 'unordered');
    }
    return new PinyinMatchInfo(0, 'none');
  }

  /**
   * 生成拼音/首字母串到传入文本字符下标的映射（用于命中高亮）。
   * 逐字符拼接结果必须与 PinyinHelper.latin(text)/initials(text) 完全一致才返回对应映射，否则对应串为空。
   */
  static buildTextMap(text: string): PinyinTextMap {
    const map: PinyinTextMap = new PinyinTextMap();
    if (text.length === 0) {
      return map;
    }
    let latinSeq: string = '';
    const latinPositions: number[] = [];
    let rawStream: string = '';
    const rawPositions: number[] = [];
    for (let i = 0; i < text.length; i++) {
      const ch: string = text.charAt(i);
      const code: number = ch.charCodeAt(0);
      const lower: string = ch.toLowerCase();
      const isAsciiAlnum: boolean = code < 0x80 && ((lower >= 'a' && lower <= 'z') ||
        (lower >= '0' && lower <= '9'));
      if (isAsciiAlnum) {
        latinSeq += lower;
        latinPositions.push(i);
        rawStream += lower;
        rawPositions.push(i);
        continue;
      }
      if (code < 0x80) {
        rawStream += ' ';
        rawPositions.push(-1);
        continue;
      }
      const part: string = PinyinHelper.raw(ch).trim();
      if (part.length === 0) {
        rawStream += ' ';
        rawPositions.push(-1);
        continue;
      }
      rawStream += ' ';
      rawPositions.push(-1);
      for (let j = 0; j < part.length; j++) {
        const pch: string = part.charAt(j);
        if ((pch >= 'a' && pch <= 'z') || (pch >= '0' && pch <= '9')) {
          rawStream += pch;
          rawPositions.push(i);
          latinSeq += pch;
          latinPositions.push(i);
        } else {
          rawStream += ' ';
          rawPositions.push(-1);
        }
      }
      rawStream += ' ';
      rawPositions.push(-1);
    }
    const expectedLatin: string = PinyinHelper.latin(text);
    if (latinSeq.length > 0 && latinSeq === expectedLatin) {
      map.latin = latinSeq;
      map.latinPositions = latinPositions;
    }
    const expectedInitials: string = PinyinHelper.initials(text);
    let initialsSeq: string = '';
    const initialsPositions: number[] = [];
    let atStart: boolean = true;
    for (let k = 0; k < rawStream.length; k++) {
      const ch: string = rawStream.charAt(k);
      const isLetter: boolean = (ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9');
      if (isLetter) {
        if (atStart) {
          initialsSeq += ch;
          initialsPositions.push(rawPositions[k]);
        }
        atStart = false;
      } else {
        atStart = true;
      }
    }
    if (initialsSeq.length > 0 && initialsSeq === expectedInitials) {
      map.initials = initialsSeq;
      map.initialsPositions = initialsPositions;
    }
    return map;
  }

  /** 匹配档位：0=未命中，1=全拼/首字母/中文无序抽字模糊，2=子串，3=前缀，4=完全匹配（查询已归一化且为简体）。 */
  static matchTier(text: string, normalizedQuery: string): number {
    return PinyinHelper.matchInfo(text, normalizedQuery).tier;
  }

  /** 原文、简体归一化原文、全拼、首字母、中文抽字任一命中即视为匹配（查询已归一化且为简体）。 */
  static matchesNormalized(text: string, normalizedQuery: string): boolean {
    if (normalizedQuery.length === 0) {
      return true;
    }
    return PinyinHelper.matchTier(text, normalizedQuery) > 0;
  }

  /** 原文、简体归一化原文、全拼、首字母任一命中即视为匹配。 */
  static matches(text: string, query: string): boolean {
    return PinyinHelper.matchesNormalized(text, PinyinHelper.normalizeQuery(query));
  }

  static normalizeQuery(text: string): string {
    if (text === PinyinHelper.lastQueryRaw) {
      return PinyinHelper.lastQueryNormalized;
    }
    const lower: string = text.trim().toLowerCase();
    let out: string = '';
    for (let i = 0; i < lower.length; i++) {
      const ch: string = lower.charAt(i);
      if (ch !== ' ') {
        out += ch;
      }
    }
    const normalized: string = PinyinHelper.simplified(out);
    PinyinHelper.lastQueryRaw = text;
    PinyinHelper.lastQueryNormalized = normalized;
    return normalized;
  }
}
