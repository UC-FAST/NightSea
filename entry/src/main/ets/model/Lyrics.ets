import { MS_PER_MINUTE, MS_PER_SECOND } from '../common/Constants';

const TENTHS_TO_MS: number = 100;
const HUNDREDTHS_TO_MS: number = 10;

export class LyricsLine {
  startTime: number = 0;
  text: string = '';
  translation: string = '';
  romaji: string = '';
}

export class Lyrics {
  lines: LyricsLine[] = [];
  hasTimeline: boolean = false;
  hasTranslation: boolean = false;
  hasRomaji: boolean = false;
}

/** 译文分节标记：合并后的歌词内容在原文后以该行引出译文 LRC 段。 */
export const LYRICS_TRANSLATION_TAG: string = '[translation]';
/** 罗马音分节标记：与译文分节独立，可同时存在、任意顺序。 */
export const LYRICS_ROMAJI_TAG: string = '[romaji]';

enum AuxLyricTarget {
  TRANSLATION = 0,
  ROMAJI = 1
}

class LyricSections {
  original: string = '';
  translation: string = '';
  romaji: string = '';
  hasTranslationTag: boolean = false;
  hasRomajiTag: boolean = false;
}

class TimedLyricEntry {
  startTime: number = 0;
  text: string = '';
}

class TimedTextBundle {
  byTime: Map<number, string> = new Map<number, string>();
  entries: TimedLyricEntry[] = [];
}

const TIME_TAG: RegExp = /\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]/g;
const OFFSET_TAG: RegExp = /\[offset:\s*([+-]?\d+)\s*\]/i;
const OFFSET_TAG_GLOBAL: RegExp = /\[offset:\s*[+-]?\d+\s*\]/gi;

/** 歌词偏移范围与步进：滑杆 ±10s、步进 100ms；微调按钮每次 0.5s。 */
export const LRC_OFFSET_MIN_MS: number = -10 * MS_PER_SECOND;
export const LRC_OFFSET_MAX_MS: number = 10 * MS_PER_SECOND;
export const LRC_OFFSET_SLIDER_STEP_MS: number = 100;
export const LRC_OFFSET_BUTTON_STEP_MS: number = 500;

/** 把偏移限制在滑杆支持范围内并取整毫秒。 */
export function clampLrcOffset(offsetMs: number): number {
  return Math.min(LRC_OFFSET_MAX_MS, Math.max(LRC_OFFSET_MIN_MS, Math.round(offsetMs)));
}

/** 读取 LRC 头部 offset 标签（毫秒）；无标签或非法值返回 0，并统一限制在滑杆范围。 */
export function readLrcOffset(content: string): number {
  const match: RegExpExecArray | null = OFFSET_TAG.exec(content);
  if (match === null) {
    return 0;
  }
  const value: number = Number(match[1]);
  return Number.isNaN(value) ? 0 : clampLrcOffset(value);
}

/** 把偏移写入歌词内容：删除全部旧标签，只在文件头保留一条规范标签。 */
export function writeLrcOffset(content: string, offsetMs: number): string {
  if (content.length === 0) {
    return content;
  }
  const value: number = clampLrcOffset(offsetMs);
  const withoutTags: string = content.replace(OFFSET_TAG_GLOBAL, '')
    .replace(/^(?:[ \t]*\r?\n)+/, '');
  return `[offset:${value}]\n${withoutTags}`;
}

/** 展示用偏移文案：正数延后、负数提前，如 +0.5s / -0.1s / 0.0s。 */
export function formatLrcOffset(offsetMs: number): string {
  const value: number = Math.round(offsetMs);
  const sign: string = value > 0 ? '+' : (value < 0 ? '-' : '');
  const absMs: number = Math.abs(value);
  const decimals: number = absMs % 100 === 0 ? 1 : 2;
  return `${sign}${(absMs / MS_PER_SECOND).toFixed(decimals)}s`;
}

/** 过滤 LRC 元数据与纯音乐占位行，避免把 (*music*) 当成歌词显示。 */
function isNoiseText(text: string): boolean {
  const value: string = text.trim().toLowerCase();
  if (value.length === 0) {
    return true;
  }
  if (value.startsWith('[') && value.endsWith(']')) {
    return true;
  }
  const wrapped: boolean =
    (value.startsWith('(') && value.endsWith(')')) || (value.startsWith('（') && value.endsWith('）'));
  if (wrapped) {
    return value.includes('music') || value.includes('instrumental') ||
      value.includes('纯音乐') || value.includes('间奏');
  }
  return false;
}

/** 纯音乐占位行常见写法；只用于判断整段歌词是否没有有效内容，属于协议常量，不做 i18n。 */
const PURE_MUSIC_MARKERS: string[] = [
  '纯音乐', '请欣赏', 'puremusic', 'instrumental', 'nomusic', 'nolyrics',
  '暂无歌词', '无歌词', '没有填词', '间奏'
];

/** 纯音乐 LRC 常见的制作人员署名行。 */
const CREDIT_MARKERS: string[] = [
  '作词', '作曲', '编曲', '制作人', '制作', '混音', '母带', '出品', '监制',
  '录音', '和声', '吉他', '贝斯', '鼓手', '弦乐', '词曲'
];

function isPureMusicLine(normalized: string): boolean {
  if (normalized.length === 0) {
    return true;
  }
  for (let i = 0; i < PURE_MUSIC_MARKERS.length; i++) {
    if (normalized.includes(PURE_MUSIC_MARKERS[i])) {
      return true;
    }
  }
  for (let i = 0; i < CREDIT_MARKERS.length; i++) {
    if (normalized.startsWith(CREDIT_MARKERS[i])) {
      return true;
    }
  }
  return normalized === 'music' || normalized === '♪';
}

/**
 * 判断歌词是否只是「纯音乐」占位，而不是可展示的详细歌词。
 * 只有所有有效行都是纯音乐/制作人员署名时才返回 true，避免误伤正常歌词。
 */
export function isInstrumentalLyrics(content: string): boolean {
  if (content.trim().length === 0) {
    return true;
  }
  const rawLines: string[] = content.split('\n');
  for (let i = 0; i < rawLines.length; i++) {
    const text: string = rawLines[i].replace(/\[[^\]]*\]/g, '').trim();
    if (text.length === 0) {
      continue;
    }
    const normalized: string = text.toLowerCase()
      .replace(/[\s，,。.!！?？、：:；;'"“”‘’()（）\[\]【】\-—_·～~｜|]/g, '');
    if (!isPureMusicLine(normalized)) {
      return false;
    }
  }
  return true;
}

function normalizeNewlines(text: string): string {
  return text.split('\r\n').join('\n').split('\r').join('\n');
}

function stripTrailingBlank(text: string): string {
  return text.replace(/[ \t\r\n]+$/, '');
}

/** 已知分节标记（trim + 小写后匹配）；未知标记返回空串。 */
function sectionTagOf(rawLine: string): string {
  const key: string = rawLine.trim().toLowerCase();
  if (key === LYRICS_TRANSLATION_TAG) {
    return LYRICS_TRANSLATION_TAG;
  }
  if (key === LYRICS_ROMAJI_TAG) {
    return LYRICS_ROMAJI_TAG;
  }
  return '';
}

function hasSectionTag(content: string, tag: string): boolean {
  const lines: string[] = normalizeNewlines(content).split('\n');
  for (let i = 0; i < lines.length; i++) {
    if (sectionTagOf(lines[i]) === tag) {
      return true;
    }
  }
  return false;
}

/** 按已知标记行（`[translation]` / `[romaji]`）把歌词内容切成原文与各附加分节。 */
function splitLyricSections(content: string): LyricSections {
  const sections = new LyricSections();
  const lines: string[] = normalizeNewlines(content).split('\n');
  const originalLines: string[] = [];
  const translationLines: string[] = [];
  const romajiLines: string[] = [];
  let currentTag: string = '';
  for (let i = 0; i < lines.length; i++) {
    const tag: string = sectionTagOf(lines[i]);
    if (tag.length > 0) {
      currentTag = tag;
      if (tag === LYRICS_TRANSLATION_TAG) {
        sections.hasTranslationTag = true;
      } else {
        sections.hasRomajiTag = true;
      }
      continue;
    }
    if (currentTag === LYRICS_TRANSLATION_TAG) {
      translationLines.push(lines[i]);
    } else if (currentTag === LYRICS_ROMAJI_TAG) {
      romajiLines.push(lines[i]);
    } else {
      originalLines.push(lines[i]);
    }
  }
  if (!sections.hasTranslationTag && !sections.hasRomajiTag) {
    sections.original = content;
    return sections;
  }
  sections.original = originalLines.join('\n');
  sections.translation = translationLines.join('\n');
  sections.romaji = romajiLines.join('\n');
  return sections;
}

function appendSection(base: string, tag: string, body: string): string {
  const trimmedBase: string = stripTrailingBlank(base);
  const trimmedBody: string = body.trim();
  if (trimmedBody.length === 0) {
    return trimmedBase;
  }
  if (trimmedBase.length === 0) {
    return `${tag}\n${trimmedBody}`;
  }
  return `${trimmedBase}\n${tag}\n${trimmedBody}`;
}

function parseTimeTags(raw: string, offsetMs: number): number[] {
  const times: number[] = [];
  TIME_TAG.lastIndex = 0;
  let match: RegExpExecArray | null = TIME_TAG.exec(raw);
  while (match !== null) {
    const minute: number = Number(match[1]);
    const second: number = Number(match[2]);
    let fraction: number = 0;
    if (match[3] !== undefined) {
      const fractionText: string = match[3];
      if (fractionText.length === 1) {
        fraction = Number(fractionText) * TENTHS_TO_MS;
      } else if (fractionText.length === 2) {
        fraction = Number(fractionText) * HUNDREDTHS_TO_MS;
      } else {
        fraction = Number(fractionText);
      }
    }
    times.push(Math.max(0, minute * MS_PER_MINUTE + second * MS_PER_SECOND + fraction + offsetMs));
    match = TIME_TAG.exec(raw);
  }
  return times;
}

/** 解析一段带时间码的 LRC，产出按时间排序的条目（用于译文配对与合并校验）。 */
function parseTimedEntries(content: string, offsetMs: number): TimedLyricEntry[] {
  const entries: TimedLyricEntry[] = [];
  if (content.length === 0) {
    return entries;
  }
  const rawLines: string[] = content.split('\n');
  for (let i = 0; i < rawLines.length; i++) {
    const raw: string = rawLines[i].trim();
    if (raw.length === 0) {
      continue;
    }
    const times: number[] = parseTimeTags(raw, offsetMs);
    if (times.length === 0) {
      continue;
    }
    const text: string = raw.replace(TIME_TAG, '').trim();
    if (isNoiseText(text)) {
      continue;
    }
    for (let j = 0; j < times.length; j++) {
      const entry = new TimedLyricEntry();
      entry.startTime = times[j];
      entry.text = text;
      entries.push(entry);
    }
  }
  entries.sort((a: TimedLyricEntry, b: TimedLyricEntry) => a.startTime - b.startTime);
  return entries;
}

function buildTimedTextBundle(content: string, offsetMs: number): TimedTextBundle | undefined {
  if (content.trim().length === 0) {
    return undefined;
  }
  const entries: TimedLyricEntry[] = parseTimedEntries(content, offsetMs);
  if (entries.length === 0) {
    return undefined;
  }
  const bundle = new TimedTextBundle();
  bundle.entries = entries;
  for (let i = 0; i < entries.length; i++) {
    const entry: TimedLyricEntry = entries[i];
    if (entry.text.length > 0 && !bundle.byTime.has(entry.startTime)) {
      bundle.byTime.set(entry.startTime, entry.text);
    }
  }
  return bundle;
}

function auxTextOf(line: LyricsLine, target: AuxLyricTarget): string {
  return target === AuxLyricTarget.TRANSLATION ? line.translation : line.romaji;
}

function setAuxText(line: LyricsLine, target: AuxLyricTarget, text: string): void {
  if (target === AuxLyricTarget.TRANSLATION) {
    line.translation = text;
  } else {
    line.romaji = text;
  }
}

/** 把某个附加分节的文本按时间戳挂到原文行上；返回是否存在任何非空附加文本。 */
function attachAuxText(lines: LyricsLine[], content: string, offsetMs: number,
  target: AuxLyricTarget): boolean {
  if (lines.length === 0) {
    return false;
  }
  const bundle: TimedTextBundle | undefined = buildTimedTextBundle(content, offsetMs);
  if (bundle === undefined) {
    return false;
  }
  let matched: number = 0;
  for (let i = 0; i < lines.length; i++) {
    const text: string | undefined = bundle.byTime.get(lines[i].startTime);
    if (text !== undefined) {
      setAuxText(lines[i], target, text);
      matched++;
    }
  }
  // 精确时间戳匹配不全且行数相同时按序兜底，容忍两侧轻微时间漂移。
  if (matched < bundle.entries.length && lines.length === bundle.entries.length) {
    for (let i = 0; i < lines.length; i++) {
      if (auxTextOf(lines[i], target).length === 0) {
        setAuxText(lines[i], target, bundle.entries[i].text);
      }
    }
  }
  for (let i = 0; i < lines.length; i++) {
    if (auxTextOf(lines[i], target).trim().length > 0) {
      return true;
    }
  }
  return false;
}

/**
 * LRC 解析纯函数。
 * 支持 [mm:ss.xx] / [mm:ss.xxx]，一行多标签会展开成多条；
 * 无时间标签的纯文本行保留下来，交给上层按行均分估算。
 * 若内容含 `[translation]` / `[romaji]` 分节，按时间戳分别挂到对应行的
 * translation / romaji 上。
 */
export function parseLrc(content: string): Lyrics {
  const result = new Lyrics();
  if (content.length === 0) {
    return result;
  }
  const sections: LyricSections = splitLyricSections(content);
  const rawLines: string[] = sections.original.split('\n');
  const timed: LyricsLine[] = [];
  const plain: string[] = [];
  const offsetMs: number = readLrcOffset(content);

  for (let i = 0; i < rawLines.length; i++) {
    const raw: string = rawLines[i].trim();
    if (raw.length === 0) {
      continue;
    }
    const times: number[] = parseTimeTags(raw, offsetMs);
    const text: string = raw.replace(TIME_TAG, '').trim();
    if (isNoiseText(text)) {
      continue;
    }
    if (times.length > 0) {
      for (let j = 0; j < times.length; j++) {
        const line = new LyricsLine();
        line.startTime = times[j];
        line.text = text;
        timed.push(line);
      }
    } else if (!text.startsWith('[')) {
      plain.push(text);
    }
  }

  if (timed.length > 0) {
    timed.sort((a: LyricsLine, b: LyricsLine) => a.startTime - b.startTime);
    result.hasTranslation = attachAuxText(timed, sections.translation, offsetMs,
      AuxLyricTarget.TRANSLATION);
    result.hasRomaji = attachAuxText(timed, sections.romaji, offsetMs, AuxLyricTarget.ROMAJI);
    result.lines = timed;
    result.hasTimeline = true;
  } else if (plain.length > 0) {
    const estimated: LyricsLine[] = [];
    for (let i = 0; i < plain.length; i++) {
      const line = new LyricsLine();
      line.text = plain[i];
      line.startTime = 0;
      estimated.push(line);
    }
    result.lines = estimated;
    result.hasTimeline = false;
  }
  return result;
}

/**
 * 把某个附加 LRC（译文或罗马音）合并进歌词内容：只替换同 tag 的旧分节，
 * 保留原文与其他附加分节；空内容/无时间码/原文为空时原样返回。
 */
function mergeLyricsSection(content: string, tag: string, sectionContent: string): string {
  if (content.trim().length === 0) {
    return content;
  }
  const normalized: string = normalizeNewlines(sectionContent).trim();
  if (normalized.length === 0) {
    return content;
  }
  const entries: TimedLyricEntry[] = parseTimedEntries(normalized, 0);
  if (entries.length === 0) {
    return content;
  }
  const base: string = stripTrailingBlank(stripLyricsSection(content, tag));
  if (base.length === 0) {
    return content;
  }
  return `${base}\n${tag}\n${normalized}\n`;
}

/** 删除指定 tag 的附加分节，保留原文与其他附加分节。 */
function stripLyricsSection(content: string, tag: string): string {
  if (content.length === 0 || !hasSectionTag(content, tag)) {
    return content;
  }
  const sections: LyricSections = splitLyricSections(content);
  let out: string = sections.original;
  if (tag !== LYRICS_TRANSLATION_TAG && sections.hasTranslationTag) {
    out = appendSection(out, LYRICS_TRANSLATION_TAG, sections.translation);
  }
  if (tag !== LYRICS_ROMAJI_TAG && sections.hasRomajiTag) {
    out = appendSection(out, LYRICS_ROMAJI_TAG, sections.romaji);
  }
  return out;
}

/** 把在线源返回的译文 LRC 合并进歌词内容：追加/替换 `[translation]` 分节。 */
export function mergeLyricsTranslation(content: string, translation: string): string {
  return mergeLyricsSection(content, LYRICS_TRANSLATION_TAG, translation);
}

/** 把在线源返回的罗马音 LRC 合并进歌词内容：追加/替换 `[romaji]` 分节。 */
export function mergeLyricsRomaji(content: string, romaji: string): string {
  return mergeLyricsSection(content, LYRICS_ROMAJI_TAG, romaji);
}

/** 去掉 `[translation]` 分节，保留原文与可能的 `[romaji]` 分节。 */
export function stripLyricsTranslation(content: string): string {
  return stripLyricsSection(content, LYRICS_TRANSLATION_TAG);
}

/** 去掉 `[romaji]` 分节，保留原文与可能的 `[translation]` 分节。 */
export function stripLyricsRomaji(content: string): string {
  return stripLyricsSection(content, LYRICS_ROMAJI_TAG);
}

/** 去掉全部附加分节（译文与罗马音），仅保留原文 LRC；无附加分节时原样返回。 */
export function stripLyricsAuxSections(content: string): string {
  if (content.length === 0 ||
    (!hasSectionTag(content, LYRICS_TRANSLATION_TAG) && !hasSectionTag(content, LYRICS_ROMAJI_TAG))) {
    return content;
  }
  return splitLyricSections(content).original;
}

/** 歌词内容是否包含配对到原文的任何译文行。 */
export function hasLyricsTranslation(content: string): boolean {
  if (content.length === 0) {
    return false;
  }
  return parseLrc(content).hasTranslation;
}

/** 歌词内容是否包含配对到原文的任何罗马音行。 */
export function hasLyricsRomaji(content: string): boolean {
  if (content.length === 0) {
    return false;
  }
  return parseLrc(content).hasRomaji;
}

/** 当前行展示文本：有译文时拼成「原文\n译文」，供桌面歌词/播控中心当前行使用。 */
export function lyricLineWithTranslation(original: string, translation: string): string {
  const trimmed: string = translation.trim();
  if (trimmed.length === 0) {
    return original;
  }
  return `${original}\n${trimmed}`;
}

/** 当前行展示文本：按原文 → 罗马音 → 译文顺序拼接非空附加行。 */
export function lyricLineWithAux(original: string, romaji: string, translation: string): string {
  let out: string = original;
  const romajiText: string = romaji.trim();
  if (romajiText.length > 0) {
    out = `${out}\n${romajiText}`;
  }
  const translationText: string = translation.trim();
  if (translationText.length > 0) {
    out = `${out}\n${translationText}`;
  }
  return out;
}

/** 内容是否包含至少一行带时间码的歌词。 */
export function hasTimedLyrics(content: string): boolean {
  if (content.length === 0) {
    return false;
  }
  return parseLrc(content).hasTimeline;
}

/** 无时间轴时按行均分，仅用于展示，不做精确对齐。 */
export function estimateTimeline(lines: LyricsLine[], durationMs: number): LyricsLine[] {
  if (durationMs <= 0 || lines.length === 0) {
    return lines;
  }
  const step: number = durationMs / (lines.length + 1);
  for (let i = 0; i < lines.length; i++) {
    lines[i].startTime = Math.floor(step * (i + 1));
  }
  return lines;
}

/** 同一时间戳最多允许锁定的行数；超过视为无时间轴歌词，不做锁定。 */
const MAX_PINNED_DUP_GROUP: number = 8;

/**
 * 二分查找当前行，避免每 100ms 线性扫描。
 * preferred 为点击/已选中的行：各歌词源会把作词/作曲/翻译行放在同一时间戳，
 * 此时保持 preferred 所指的行，避免点击后被拉到该时间戳的最后一行。
 */
export function findLineIndex(lines: LyricsLine[], timeMs: number, preferred: number = -1): number {
  if (lines.length === 0) {
    return -1;
  }
  let low: number = 0;
  let high: number = lines.length - 1;
  let answer: number = -1;
  while (low <= high) {
    const mid: number = Math.floor((low + high) / 2);
    if (lines[mid].startTime <= timeMs) {
      answer = mid;
      low = mid + 1;
    } else {
      high = mid - 1;
    }
  }
  if (answer < 0 || preferred < 0 || preferred >= lines.length) {
    return answer;
  }
  const groupTime: number = lines[answer].startTime;
  if (lines[preferred].startTime !== groupTime) {
    return answer;
  }
  // 从组末行向前回溯该时间戳的组首，统计连续行数。
  let groupStart: number = answer;
  while (groupStart > 0 && lines[groupStart - 1].startTime === groupTime) {
    groupStart--;
  }
  // 整段都是同一时间戳（无时间轴兜底失败）：不锁定，避免高亮永久停在被点行。
  if (answer - groupStart + 1 > MAX_PINNED_DUP_GROUP) {
    return answer;
  }
  if (preferred < groupStart || preferred > answer) {
    return answer;
  }
  return preferred;
}
