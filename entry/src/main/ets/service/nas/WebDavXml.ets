import { NasEntry } from '../../model/NasConnection';
import { remoteFileName } from '../../common/NasPath';
import { normalizeRemotePath } from '../../common/RemotePath';
import { hrefToRemotePath } from './WebDavUrl';
import { isAudioPath } from '../../common/FolderPath';

export const WEBDAV_PROPFIND_BODY: string =
  '<?xml version="1.0" encoding="utf-8"?>' +
    '<d:propfind xmlns:d="DAV:">' +
    '<d:prop>' +
    '<d:displayname/>' +
    '<d:resourcetype/>' +
    '<d:getcontentlength/>' +
    '<d:getlastmodified/>' +
    '<d:getcontenttype/>' +
    '</d:prop>' +
    '</d:propfind>';

export function buildPropfindBody(): string {
  return WEBDAV_PROPFIND_BODY;
}

export enum WebDavXmlEventType {
  START_TAG = 0,
  END_TAG = 1,
  TEXT = 2
}

/** 轻量 XML 事件；只服务 WebDAV 207 解析，避免依赖设备侧原生解析器。 */
export class WebDavXmlEvent {
  type: WebDavXmlEventType = WebDavXmlEventType.TEXT;
  name: string = '';
  text: string = '';
}

function localName(name: string): string {
  const colon: number = name.indexOf(':');
  return colon >= 0 ? name.substring(colon + 1) : name;
}

function findTagEnd(text: string, start: number): number {
  let quote: string = '';
  for (let i = start; i < text.length; i++) {
    const ch: string = text.charAt(i);
    if (quote.length > 0) {
      if (ch === quote) {
        quote = '';
      }
      continue;
    }
    if (ch === '"' || ch === '\'') {
      quote = ch;
      continue;
    }
    if (ch === '>') {
      return i;
    }
  }
  return text.length - 1;
}

/** 解码 XML 文本实体；未知实体原样保留。 */
export function decodeXmlEntities(text: string): string {
  let result: string = '';
  let index: number = 0;
  while (index < text.length) {
    const amp: number = text.indexOf('&', index);
    if (amp < 0) {
      result += text.substring(index);
      break;
    }
    result += text.substring(index, amp);
    const semi: number = text.indexOf(';', amp + 1);
    if (semi < 0) {
      result += text.substring(amp);
      break;
    }
    const entity: string = text.substring(amp + 1, semi);
    if (entity === 'lt') {
      result += '<';
    } else if (entity === 'gt') {
      result += '>';
    } else if (entity === 'amp') {
      result += '&';
    } else if (entity === 'quot') {
      result += '"';
    } else if (entity === 'apos') {
      result += '\'';
    } else if (entity.startsWith('#x') || entity.startsWith('#X')) {
      const code: number = Number.parseInt(entity.substring(2), 16);
      result += Number.isNaN(code) ? `&${entity};` : String.fromCharCode(code);
    } else if (entity.startsWith('#')) {
      const code: number = Number.parseInt(entity.substring(1), 10);
      result += Number.isNaN(code) ? `&${entity};` : String.fromCharCode(code);
    } else {
      result += `&${entity};`;
    }
    index = semi + 1;
  }
  return result;
}

/** 最小 XML 事件扫描器：支持命名空间前缀、自闭合标签、CDATA、注释与常见实体。 */
export function parseXmlEvents(xmlText: string): WebDavXmlEvent[] {
  const events: WebDavXmlEvent[] = [];
  let index: number = 0;
  while (index < xmlText.length) {
    const lt: number = xmlText.indexOf('<', index);
    if (lt < 0) {
      const tail: string = decodeXmlEntities(xmlText.substring(index));
      if (tail.trim().length > 0) {
        const event: WebDavXmlEvent = new WebDavXmlEvent();
        event.type = WebDavXmlEventType.TEXT;
        event.text = tail;
        events.push(event);
      }
      break;
    }
    if (lt > index) {
      const text: string = decodeXmlEntities(xmlText.substring(index, lt));
      if (text.trim().length > 0) {
        const event: WebDavXmlEvent = new WebDavXmlEvent();
        event.type = WebDavXmlEventType.TEXT;
        event.text = text;
        events.push(event);
      }
    }
    if (xmlText.startsWith('<!--', lt)) {
      const end: number = xmlText.indexOf('-->', lt + 4);
      index = end < 0 ? xmlText.length : end + 3;
      continue;
    }
    if (xmlText.startsWith('<![CDATA[', lt)) {
      const end: number = xmlText.indexOf(']]>', lt + 9);
      const text: string = end < 0 ? xmlText.substring(lt + 9) : xmlText.substring(lt + 9, end);
      if (text.length > 0) {
        const event: WebDavXmlEvent = new WebDavXmlEvent();
        event.type = WebDavXmlEventType.TEXT;
        event.text = text;
        events.push(event);
      }
      index = end < 0 ? xmlText.length : end + 3;
      continue;
    }
    if (xmlText.startsWith('<?', lt)) {
      const end: number = xmlText.indexOf('?>', lt + 2);
      index = end < 0 ? xmlText.length : end + 2;
      continue;
    }
    if (xmlText.startsWith('<!', lt)) {
      const end: number = findTagEnd(xmlText, lt + 2);
      index = end + 1;
      continue;
    }
    const end: number = findTagEnd(xmlText, lt + 1);
    if (end < 0) {
      break;
    }
    let content: string = xmlText.substring(lt + 1, end).trim();
    if (content.length === 0) {
      index = end + 1;
      continue;
    }
    if (content.startsWith('/')) {
      const event: WebDavXmlEvent = new WebDavXmlEvent();
      event.type = WebDavXmlEventType.END_TAG;
      event.name = localName(content.substring(1).trim());
      events.push(event);
      index = end + 1;
      continue;
    }
    const selfClosing: boolean = content.endsWith('/');
    if (selfClosing) {
      content = content.substring(0, content.length - 1).trim();
    }
    const space: number = content.indexOf(' ');
    const name: string = localName(space >= 0 ? content.substring(0, space) : content);
    const startEvent: WebDavXmlEvent = new WebDavXmlEvent();
    startEvent.type = WebDavXmlEventType.START_TAG;
    startEvent.name = name;
    events.push(startEvent);
    if (selfClosing) {
      const endEvent: WebDavXmlEvent = new WebDavXmlEvent();
      endEvent.type = WebDavXmlEventType.END_TAG;
      endEvent.name = name;
      events.push(endEvent);
    }
    index = end + 1;
  }
  return events;
}

class WebDavDraft {
  href: string = '';
  sizeText: string = '';
  modifiedText: string = '';
  mimeType: string = '';
  statusText: string = '';
  isDirectory: boolean = false;
  hasOkStatus: boolean = false;
  hasNotFoundStatus: boolean = false;
}

function parseSize(text: string): number {
  const value: number = Number(text.trim());
  if (!Number.isFinite(value) || value <= 0) {
    return 0;
  }
  return Math.floor(value);
}

function parseModifiedAt(text: string): number {
  const trimmed: string = text.trim();
  if (trimmed.length === 0) {
    return 0;
  }
  const time: number = new Date(trimmed).getTime();
  return Number.isNaN(time) ? 0 : time;
}

function finalizeDraft(draft: WebDavDraft, baseUrl: string, requestPath: string,
  entries: NasEntry[]): void {
  if (draft.href.trim().length === 0) {
    return;
  }
  if (draft.hasNotFoundStatus && !draft.hasOkStatus) {
    return;
  }
  const path: string = hrefToRemotePath(draft.href, baseUrl);
  if (path.length === 0 || path === normalizeRemotePath(requestPath)) {
    return;
  }
  const name: string = remoteFileName(path);
  if (name.length === 0) {
    return;
  }
  if (!draft.isDirectory && !isAudioPath(name.toLowerCase())) {
    return;
  }
  const entry: NasEntry = new NasEntry();
  entry.name = name;
  entry.path = path;
  entry.isDirectory = draft.isDirectory;
  entry.size = parseSize(draft.sizeText);
  entry.modifiedAt = parseModifiedAt(draft.modifiedText);
  entry.mimeType = draft.mimeType.trim();
  entries.push(entry);
}

/**
 * 解析 WebDAV 207 Multi-Status。
 * 只保留目录与音频文件；服务器返回的目录自身会被过滤。
 */
export function parseWebDavMultiStatus(xmlText: string, baseUrl: string, requestPath: string): NasEntry[] {
  const entries: NasEntry[] = [];
  if (xmlText.trim().length === 0) {
    return entries;
  }
  const events: WebDavXmlEvent[] = parseXmlEvents(xmlText);
  let current: WebDavDraft | undefined = undefined;
  const stack: string[] = [];
  for (let i = 0; i < events.length; i++) {
    const event: WebDavXmlEvent = events[i];
    if (event.type === WebDavXmlEventType.START_TAG) {
      if (event.name === 'response') {
        current = new WebDavDraft();
      } else if (event.name === 'collection' && current !== undefined &&
        stack.indexOf('resourcetype') >= 0) {
        current.isDirectory = true;
      }
      stack.push(event.name);
      continue;
    }
    if (event.type === WebDavXmlEventType.TEXT) {
      if (current !== undefined && stack.length > 0) {
        const tag: string = stack[stack.length - 1];
        if (tag === 'href') {
          current.href += event.text;
        } else if (tag === 'getcontentlength') {
          current.sizeText += event.text;
        } else if (tag === 'getlastmodified') {
          current.modifiedText += event.text;
        } else if (tag === 'getcontenttype') {
          current.mimeType += event.text;
        } else if (tag === 'status') {
          current.statusText += event.text;
          if (current.statusText.indexOf('200') >= 0) {
            current.hasOkStatus = true;
          }
          if (current.statusText.indexOf('404') >= 0) {
            current.hasNotFoundStatus = true;
          }
        }
      }
      continue;
    }
    if (event.type === WebDavXmlEventType.END_TAG) {
      if (event.name === 'response' && current !== undefined) {
        finalizeDraft(current, baseUrl, requestPath, entries);
        current = undefined;
      }
      if (stack.length > 0) {
        stack.pop();
      }
    }
  }
  entries.sort((a: NasEntry, b: NasEntry): number => {
    if (a.isDirectory !== b.isDirectory) {
      return a.isDirectory ? -1 : 1;
    }
    return a.name.localeCompare(b.name);
  });
  return entries;
}
