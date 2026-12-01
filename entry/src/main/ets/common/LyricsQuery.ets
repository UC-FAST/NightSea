import { UNKNOWN_ARTIST, UNKNOWN_ALBUM } from './Constants';
/**
 * 歌词检索的纯文本工具：归一化、未知歌手判断、歌名/歌手查询变体。
 *
 * 目的：同一个音频文件在不同歌词源上的命名差异很大（Live / Remastered / feat. /
 * 多位歌手用 `/`、`&`、`、` 连接），先用原文查询，失败后再用归一化结果重试。
 * 只做字符串处理，不发起网络请求，便于复用与排查。
 */

export function normalizeText(text: string): string {
  return text.trim().toLowerCase();
}

/** 第三方接口会把缺失字段返回为 null，统一转成空串，避免解析时抛异常。 */
export function textOf(value: string | undefined): string {
  if (typeof value === 'string') {
    return value.trim();
  }
  return '';
}

export function containsText(a: string, b: string): boolean {
  if (a.length === 0 || b.length === 0) {
    return false;
  }
  // 单字符包含关系误匹配率太高（如歌名 “a”），只接受完全相等
  const shorter: string = a.length < b.length ? a : b;
  if (shorter.length < 2) {
    return a === b;
  }
  return a.includes(b) || b.includes(a);
}

/** 第三方数据与中文标签的未知歌手别名，属于协议常量，不做 i18n。 */
export function isUnknownArtist(artist: string): boolean {
  const name: string = normalizeText(artist);
  return name.length === 0 || name === UNKNOWN_ARTIST || name === 'unknown' || name === '未知' ||
    name === 'various artists' || name === '群星';
}

/** 专辑名是否缺失。文件夹名兜底时也会用到。 */
export function isUnknownAlbum(album: string): boolean {
  const name: string = normalizeText(album);
  return name.length === 0 || name === UNKNOWN_ALBUM || name === 'unknown album' || name === 'unknown';
}

/**
 * 专辑名归一化：去掉常见标点并压缩空格。
 * 本地标签与在线曲库的专辑名通常只差标点（"Mozart: Le nozze di Figaro, K.492"），
 * 归一化后才能做包含匹配。
 */
export function normalizeAlbumName(text: string): string {
  let out: string = text.toLowerCase();
  const junk: string[] = [':', '：', ',', '，', '.', '。', '-', '–', '—', '_', '(', ')', '（', '）',
    '[', ']', '【', '】', '!', '！', '?', '？', '\'', '"', '“', '”', '‘', '’', '、', '/', '&', '·'];
  for (let i = 0; i < junk.length; i++) {
    out = out.split(junk[i]).join(' ');
  }
  return out.split(/\s+/).join(' ').trim();
}

/**
 * 歌名变体：原文优先，其次去掉尾部括号内容与常见后缀。
 * 返回数组最多 2 项，避免对歌词源发起过多请求。
 */
export function titleVariants(title: string): string[] {
  const variants: string[] = [];
  const original: string = title.trim();
  if (original.length === 0) {
    return variants;
  }
  variants.push(original);

  let cleaned: string = original;
  let changed: boolean = true;
  const openers: string[] = ['(', '（', '[', '【'];
  const closers: string[] = [')', '）', ']', '】'];
  while (changed) {
    changed = false;
    for (let i = 0; i < closers.length; i++) {
      if (cleaned.endsWith(closers[i])) {
        const start: number = cleaned.lastIndexOf(openers[i]);
        if (start > 0) {
          cleaned = cleaned.substring(0, start).trim();
          changed = true;
        }
      }
    }
  }

  const tokens: string[] = [' feat.', ' feat ', ' ft.', ' ft ', ' - live', ' - remaster',
    ' - remastered', ' - instrumental', ' - inst', ' - karaoke', ' - 伴奏'];
  const lower: string = cleaned.toLowerCase();
  let cut: number = -1;
  for (let i = 0; i < tokens.length; i++) {
    const index: number = lower.indexOf(tokens[i]);
    if (index > 0 && (cut < 0 || index < cut)) {
      cut = index;
    }
  }
  if (cut > 0) {
    cleaned = cleaned.substring(0, cut).trim();
  }

  if (cleaned.length > 0 && cleaned !== original && variants.indexOf(cleaned) < 0) {
    variants.push(cleaned);
  }
  return variants;
}

/**
 * 歌手变体：原文优先，其次取第一个合作歌手。
 * 未知歌手返回空数组，调用方据此省略 artist 参数。
 */
export function artistVariants(artist: string): string[] {
  const variants: string[] = [];
  const original: string = artist.trim();
  if (original.length === 0 || isUnknownArtist(original)) {
    return variants;
  }
  variants.push(original);

  const separators: string[] = ['/', '&', '、', ',', '，', ';', '；'];
  let first: string = original;
  let cut: number = -1;
  for (let i = 0; i < separators.length; i++) {
    const index: number = first.indexOf(separators[i]);
    if (index > 0 && (cut < 0 || index < cut)) {
      cut = index;
    }
  }
  if (cut > 0) {
    first = first.substring(0, cut).trim();
  }
  const featIndex: number = first.toLowerCase().indexOf(' feat.');
  if (featIndex > 0) {
    first = first.substring(0, featIndex).trim();
  }

  if (first.length > 0 && first !== original && variants.indexOf(first) < 0) {
    variants.push(first);
  }
  return variants;
}
