import { MS_PER_MINUTE, MS_PER_SECOND } from '../common/Constants';

const TENTHS_TO_MS: number = 100;
const HUNDREDTHS_TO_MS: number = 10;

export class LyricsLine {
  startTime: number = 0;
  text: string = '';
}

export class Lyrics {
  lines: LyricsLine[] = [];
  hasTimeline: boolean = false;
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

/**
 * LRC 解析纯函数。
 * 支持 [mm:ss.xx] / [mm:ss.xxx]，一行多标签会展开成多条；
 * 无时间标签的纯文本行保留下来，交给上层按行均分估算。
 */
export function parseLrc(content: string): Lyrics {
  const result = new Lyrics();
  if (content.length === 0) {
    return result;
  }
  const rawLines: string[] = content.split('\n');
  const timed: LyricsLine[] = [];
  const plain: string[] = [];
  const offsetMs: number = readLrcOffset(content);

  for (let i = 0; i < rawLines.length; i++) {
    const raw: string = rawLines[i].trim();
    if (raw.length === 0) {
      continue;
    }
    TIME_TAG.lastIndex = 0;
    const times: number[] = [];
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
