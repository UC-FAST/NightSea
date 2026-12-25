import { PinyinHelper, PinyinTextMap } from './PinyinHelper';

/** 高亮文本片段：highlighted 为 true 时使用命中样式渲染。 */
export class SearchHighlightSegment {
  text: string = '';
  highlighted: boolean = false;

  constructor(text: string, highlighted: boolean) {
    this.text = text;
    this.highlighted = highlighted;
  }
}

class SearchHighlightRange {
  start: number;
  end: number;

  constructor(start: number, end: number) {
    this.start = start;
    this.end = end;
  }
}

function collectRanges(lowerText: string, normalizedQuery: string): SearchHighlightRange[] {
  const ranges: SearchHighlightRange[] = [];
  if (normalizedQuery.length === 0) {
    return ranges;
  }
  let from: number = 0;
  while (from <= lowerText.length - normalizedQuery.length) {
    const index: number = lowerText.indexOf(normalizedQuery, from);
    if (index < 0) {
      break;
    }
    ranges.push(new SearchHighlightRange(index, index + normalizedQuery.length));
    from = index + normalizedQuery.length;
  }
  return ranges;
}

/**
 * 无序抽字命中区间：按原文顺序，为查询中的每个汉字取所需次数的首次出现位置；
 * 相邻命中合并；若某个字出现次数不足则整体返回空数组（与 matchTier 判定一致，不高亮）。
 */
function collectUnorderedHanRanges(lowerText: string, normalizedQuery: string): SearchHighlightRange[] {
  const ranges: SearchHighlightRange[] = [];
  if (normalizedQuery.length < 2 || lowerText.length < normalizedQuery.length) {
    return ranges;
  }
  const needed: Map<number, number> = new Map<number, number>();
  for (let i = 0; i < normalizedQuery.length; i++) {
    const code: number = normalizedQuery.charCodeAt(i);
    const count: number | undefined = needed.get(code);
    needed.set(code, count !== undefined ? count + 1 : 1);
  }
  for (let i = 0; i < lowerText.length && needed.size > 0; i++) {
    const code: number = lowerText.charCodeAt(i);
    const count: number | undefined = needed.get(code);
    if (count === undefined) {
      continue;
    }
    if (ranges.length > 0 && ranges[ranges.length - 1].end === i) {
      ranges[ranges.length - 1].end = i + 1;
    } else {
      ranges.push(new SearchHighlightRange(i, i + 1));
    }
    if (count <= 1) {
      needed.delete(code);
    } else {
      needed.set(code, count - 1);
    }
  }
  if (needed.size > 0) {
    return [];
  }
  return ranges;
}

/** 原文字符下标（升序，可重复）转不重叠升序区间；相邻/重复下标合并。 */
function mergeIndexRanges(indices: number[]): SearchHighlightRange[] {
  const ranges: SearchHighlightRange[] = [];
  for (let i = 0; i < indices.length; i++) {
    const index: number = indices[i];
    if (index < 0) {
      continue;
    }
    if (ranges.length > 0) {
      const last: SearchHighlightRange = ranges[ranges.length - 1];
      if (last.end === index) {
        last.end = index + 1;
        continue;
      }
      if (last.end > index) {
        continue;
      }
    }
    ranges.push(new SearchHighlightRange(index, index + 1));
  }
  return ranges;
}

/** 在映射串（latin/initials）中找全部命中，转回原文字符下标并合并为不重叠升序区间。 */
function collectMappedRanges(mapped: string, positions: number[], normalizedQuery: string): SearchHighlightRange[] {
  if (mapped.length === 0 || mapped.length !== positions.length) {
    return [];
  }
  const mappedRanges: SearchHighlightRange[] = collectRanges(mapped, normalizedQuery);
  if (mappedRanges.length === 0) {
    return [];
  }
  const indices: number[] = [];
  for (let i = 0; i < mappedRanges.length; i++) {
    for (let k = mappedRanges[i].start; k < mappedRanges[i].end; k++) {
      indices.push(positions[k]);
    }
  }
  return mergeIndexRanges(indices);
}

/**
 * 把文本切分为高亮片段；返回空数组表示不做高亮（调用方渲染普通 Text）。
 * 查询需为已归一化（小写、去空格、转简体）的搜索词。
 * 规则：原文小写连续命中；否则繁体转简体后连续命中（与原文等长时映射回原文下标）；
 * 仍未命中且查询为 2 个以上纯汉字时，按无序多重集命中并高亮所需次数的首次出现位置；
 * 仍无命中但匹配方式为拼音/首字母时，按映射回原文字符高亮（分隔符不高亮，映射不可对齐时不显示）。
 */
export function searchHighlightSegments(text: string, normalizedQuery: string): SearchHighlightSegment[] {
  if (text.length === 0 || normalizedQuery.length === 0) {
    return [];
  }
  const lower: string = text.toLowerCase();
  let ranges: SearchHighlightRange[] = [];
  if (lower.length === text.length) {
    ranges = collectRanges(lower, normalizedQuery);
  }
  const simplified: string = PinyinHelper.simplified(text);
  const simplifiedLower: string = simplified.toLowerCase();
  const simplifiedMappable: boolean = simplified.length === text.length &&
    simplifiedLower.length === text.length;
  if (ranges.length === 0 && simplifiedMappable) {
    ranges = collectRanges(simplifiedLower, normalizedQuery);
  }
  if (ranges.length === 0 && simplifiedMappable && normalizedQuery.length >= 2 &&
    PinyinHelper.isPureHan(normalizedQuery)) {
    ranges = collectUnorderedHanRanges(simplifiedLower, normalizedQuery);
  }
  if (ranges.length === 0 && simplifiedMappable) {
    const kind: string = PinyinHelper.matchInfo(text, normalizedQuery).kind;
    if (kind === 'pinyin' || kind === 'initials') {
      const map: PinyinTextMap = PinyinHelper.buildTextMap(simplified);
      if (kind === 'pinyin') {
        ranges = collectMappedRanges(map.latin, map.latinPositions, normalizedQuery);
      } else {
        ranges = collectMappedRanges(map.initials, map.initialsPositions, normalizedQuery);
      }
    }
  }
  if (ranges.length === 0) {
    return [];
  }
  const segments: SearchHighlightSegment[] = [];
  let cursor: number = 0;
  for (let i = 0; i < ranges.length; i++) {
    const range: SearchHighlightRange = ranges[i];
    if (range.start > cursor) {
      segments.push(new SearchHighlightSegment(text.substring(cursor, range.start), false));
    }
    segments.push(new SearchHighlightSegment(text.substring(range.start, range.end), true));
    cursor = range.end;
  }
  if (cursor < text.length) {
    segments.push(new SearchHighlightSegment(text.substring(cursor), false));
  }
  return segments;
}
