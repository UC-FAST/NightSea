/** 轻量 XML 节点；仅保留 DLNA/UPnP 解析所需的本地名、属性与文本。 */
export class DlnaXmlNode {
  rawName: string = '';
  name: string = '';
  attributes: Map<string, string> = new Map<string, string>();
  text: string = '';
  children: DlnaXmlNode[] = [];

  attr(name: string): string {
    const direct: string | undefined = this.attributes.get(name);
    if (direct !== undefined) {
      return direct;
    }
    const target: string = name.toLowerCase();
    let result: string = '';
    this.attributes.forEach((value: string, key: string): void => {
      if (result.length === 0 && localTagName(key) === target) {
        result = value;
      }
    });
    return result;
  }

  firstChild(localName: string): DlnaXmlNode | undefined {
    const target: string = localName.toLowerCase();
    for (let i = 0; i < this.children.length; i++) {
      if (this.children[i].name === target) {
        return this.children[i];
      }
    }
    return undefined;
  }

  childrenNamed(localName: string): DlnaXmlNode[] {
    const target: string = localName.toLowerCase();
    const result: DlnaXmlNode[] = [];
    for (let i = 0; i < this.children.length; i++) {
      if (this.children[i].name === target) {
        result.push(this.children[i]);
      }
    }
    return result;
  }

  /** 第一个同名子节点的完整文本（含嵌套文本/CDATA 解码后内容）。 */
  textOf(localName: string): string {
    const child: DlnaXmlNode | undefined = this.firstChild(localName);
    return child === undefined ? '' : fullText(child).trim();
  }

  /** 深度优先查找所有指定本地名的后代节点。 */
  findDescendants(localName: string): DlnaXmlNode[] {
    const target: string = localName.toLowerCase();
    const result: DlnaXmlNode[] = [];
    collectDescendants(this, target, result);
    return result;
  }
}

function collectDescendants(node: DlnaXmlNode, target: string, result: DlnaXmlNode[]): void {
  for (let i = 0; i < node.children.length; i++) {
    const child: DlnaXmlNode = node.children[i];
    if (child.name === target) {
      result.push(child);
    }
    collectDescendants(child, target, result);
  }
}

function fullText(node: DlnaXmlNode): string {
  let result: string = node.text;
  for (let i = 0; i < node.children.length; i++) {
    result += fullText(node.children[i]);
  }
  return result;
}

export function localTagName(name: string): string {
  const colon: number = name.lastIndexOf(':');
  return (colon >= 0 ? name.substring(colon + 1) : name).toLowerCase();
}

export function decodeXmlEntities(input: string): string {
  if (input.indexOf('&') < 0) {
    return input;
  }
  let result: string = '';
  let index: number = 0;
  while (index < input.length) {
    const amp: number = input.indexOf('&', index);
    if (amp < 0) {
      result += input.substring(index);
      break;
    }
    result += input.substring(index, amp);
    const semi: number = input.indexOf(';', amp);
    if (semi < 0 || semi - amp > 12) {
      result += '&';
      index = amp + 1;
      continue;
    }
    const entity: string = input.substring(amp + 1, semi);
    const decoded: string | undefined = decodeEntity(entity);
    if (decoded === undefined) {
      result += `&${entity};`;
    } else {
      result += decoded;
    }
    index = semi + 1;
  }
  return result;
}

function decodeEntity(entity: string): string | undefined {
  if (entity === 'amp') {
    return '&';
  }
  if (entity === 'lt') {
    return '<';
  }
  if (entity === 'gt') {
    return '>';
  }
  if (entity === 'quot') {
    return '"';
  }
  if (entity === 'apos') {
    return '\'';
  }
  if (entity.startsWith('#x') || entity.startsWith('#X')) {
    const code: number = parseInt(entity.substring(2), 16);
    if (Number.isFinite(code) && code > 0 && code <= 0x10FFFF) {
      return codePointToString(code);
    }
    return undefined;
  }
  if (entity.startsWith('#')) {
    const code: number = parseInt(entity.substring(1), 10);
    if (Number.isFinite(code) && code > 0 && code <= 0x10FFFF) {
      return codePointToString(code);
    }
    return undefined;
  }
  return undefined;
}

function codePointToString(code: number): string {
  if (code <= 0xFFFF) {
    return String.fromCharCode(code);
  }
  const adjusted: number = code - 0x10000;
  return String.fromCharCode(0xD800 + (adjusted >> 10), 0xDC00 + (adjusted & 0x3FF));
}

export function escapeXmlText(input: string): string {
  return input.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;').replace(/'/g, '&apos;');
}

/** 解析 XML 文本为根节点；格式不完整或为空时返回 undefined，不抛出异常。 */
export function parseDlnaXml(xml: string): DlnaXmlNode | undefined {
  if (typeof xml !== 'string' || xml.length === 0) {
    return undefined;
  }
  const stack: DlnaXmlNode[] = [];
  let root: DlnaXmlNode | undefined = undefined;
  let i: number = 0;
  const length: number = xml.length;
  while (i < length) {
    const lt: number = xml.indexOf('<', i);
    if (lt < 0) {
      appendTextNode(stack, decodeXmlEntities(xml.substring(i)));
      break;
    }
    if (lt > i) {
      appendTextNode(stack, decodeXmlEntities(xml.substring(i, lt)));
    }
    if (xml.startsWith('<!--', lt)) {
      const endComment: number = xml.indexOf('-->', lt + 4);
      if (endComment < 0) {
        break;
      }
      i = endComment + 3;
      continue;
    }
    if (xml.startsWith('<![CDATA[', lt)) {
      const endCdata: number = xml.indexOf(']]>', lt + 9);
      if (endCdata < 0) {
        appendRawText(stack, xml.substring(lt + 9));
        break;
      }
      appendRawText(stack, xml.substring(lt + 9, endCdata));
      i = endCdata + 3;
      continue;
    }
    if (xml.startsWith('<?', lt)) {
      const endPi: number = xml.indexOf('?>', lt + 2);
      if (endPi < 0) {
        break;
      }
      i = endPi + 2;
      continue;
    }
    if (xml.startsWith('<!', lt)) {
      const endDecl: number = xml.indexOf('>', lt + 2);
      if (endDecl < 0) {
        break;
      }
      i = endDecl + 1;
      continue;
    }
    if (xml.startsWith('</', lt)) {
      const endClose: number = xml.indexOf('>', lt + 2);
      if (endClose < 0) {
        break;
      }
      const closeRaw: string = xml.substring(lt + 2, endClose).trim();
      const closeLocal: string = localTagName(closeRaw);
      for (let depth = stack.length - 1; depth >= 0; depth--) {
        if (stack[depth].name === closeLocal) {
          stack.length = depth;
          break;
        }
      }
      i = endClose + 1;
      continue;
    }
    const tagEnd: number = findTagEnd(xml, lt + 1);
    if (tagEnd < 0) {
      break;
    }
    const inside: string = xml.substring(lt + 1, tagEnd);
    const selfClosing: boolean = inside.trimEnd().endsWith('/');
    const nodeText: string = selfClosing ? inside.trimEnd().slice(0, -1) : inside;
    const node: DlnaXmlNode | undefined = parseStartTag(nodeText);
    i = tagEnd + 1;
    if (node === undefined) {
      continue;
    }
    if (stack.length > 0) {
      stack[stack.length - 1].children.push(node);
    } else if (root === undefined) {
      root = node;
    }
    if (!selfClosing) {
      stack.push(node);
    }
  }
  return root;
}

function findTagEnd(xml: string, start: number): number {
  let quote: string = '';
  for (let i = start; i < xml.length; i++) {
    const ch: string = xml.charAt(i);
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
  return -1;
}

function parseStartTag(source: string): DlnaXmlNode | undefined {
  let i: number = 0;
  const length: number = source.length;
  while (i < length && /\s/.test(source.charAt(i))) {
    i++;
  }
  const nameStart: number = i;
  while (i < length && !/\s/.test(source.charAt(i)) && source.charAt(i) !== '/') {
    i++;
  }
  const rawName: string = source.substring(nameStart, i);
  if (rawName.length === 0) {
    return undefined;
  }
  const node: DlnaXmlNode = new DlnaXmlNode();
  node.rawName = rawName;
  node.name = localTagName(rawName);
  while (i < length) {
    while (i < length && /\s/.test(source.charAt(i))) {
      i++;
    }
    if (i >= length || source.charAt(i) === '/') {
      break;
    }
    const attrStart: number = i;
    while (i < length && !/\s/.test(source.charAt(i)) && source.charAt(i) !== '=' &&
      source.charAt(i) !== '/') {
      i++;
    }
    const attrName: string = source.substring(attrStart, i);
    while (i < length && /\s/.test(source.charAt(i))) {
      i++;
    }
    if (i >= length || source.charAt(i) !== '=') {
      if (attrName.length === 0) {
        break;
      }
      node.attributes.set(attrName, '');
      continue;
    }
    i++;
    while (i < length && /\s/.test(source.charAt(i))) {
      i++;
    }
    if (i >= length) {
      break;
    }
    const quote: string = source.charAt(i);
    if (quote !== '"' && quote !== '\'') {
      const valueStart: number = i;
      while (i < length && !/\s/.test(source.charAt(i))) {
        i++;
      }
      if (attrName.length > 0) {
        node.attributes.set(attrName, decodeXmlEntities(source.substring(valueStart, i)));
      }
      continue;
    }
    i++;
    const valueStart: number = i;
    const quoteEnd: number = source.indexOf(quote, i);
    if (quoteEnd < 0) {
      if (attrName.length > 0) {
        node.attributes.set(attrName, decodeXmlEntities(source.substring(valueStart)));
      }
      break;
    }
    if (attrName.length > 0) {
      node.attributes.set(attrName, decodeXmlEntities(source.substring(valueStart, quoteEnd)));
    }
    i = quoteEnd + 1;
  }
  return node;
}

function appendTextNode(stack: DlnaXmlNode[], text: string): void {
  if (stack.length > 0 && text.length > 0) {
    stack[stack.length - 1].text += text;
  }
}

function appendRawText(stack: DlnaXmlNode[], raw: string): void {
  if (stack.length > 0 && raw.length > 0) {
    stack[stack.length - 1].text += raw;
  }
}
