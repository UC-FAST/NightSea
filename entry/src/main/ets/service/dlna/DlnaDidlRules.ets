import { WebDavEntry } from '../../model/WebDavConnection';
import {
  isValidDlnaDescriptionUrl,
  parseDlnaConnectionConfig,
  resolveDlnaUrl
} from './DlnaConnectionRules';
import {
  dlnaFileNameFromUrl,
  parseDlnaDurationMs,
  parseDlnaPositiveInt,
  pathForObjectId
} from './DlnaPathRules';
import { DlnaBrowseResponse } from './DlnaSoapRules';
import { DlnaXmlNode, parseDlnaXml } from './DlnaXml';

function parseProtocolInfoMime(protocolInfo: string): string {
  const parts: string[] = protocolInfo.split(':');
  if (parts.length < 3) {
    return '';
  }
  const raw: string = parts[2];
  const semicolon: number = raw.indexOf(';');
  return (semicolon >= 0 ? raw.substring(0, semicolon) : raw).trim().toLowerCase();
}

function looksLikeAudio(node: DlnaXmlNode, mimeFromRes: string): boolean {
  const musicClass: string = node.textOf('class').toLowerCase();
  if (musicClass.length > 0) {
    if (musicClass.indexOf('audioitem') >= 0) {
      return true;
    }
    if (musicClass.indexOf('videoitem') >= 0 || musicClass.indexOf('imageitem') >= 0) {
      return false;
    }
  }
  return mimeFromRes.startsWith('audio/');
}

/** 把 DIDL-Lite 的 container/item 转为 WebDavEntry（仅含目录与音频文件）。 */
export function parseDidlXml(didlXml: string, baseUrl: string, parentObjectId: string): WebDavEntry[] {
  const result: WebDavEntry[] = [];
  if (typeof didlXml !== 'string' || didlXml.trim().length === 0) {
    return result;
  }
  const root: DlnaXmlNode | undefined = parseDlnaXml(didlXml);
  if (root === undefined) {
    return result;
  }
  for (let i = 0; i < root.children.length; i++) {
    const child: DlnaXmlNode = root.children[i];
    if (child.name === 'container') {
      const entry: WebDavEntry | undefined = parseContainerNode(child, parentObjectId);
      if (entry !== undefined) {
        result.push(entry);
      }
    } else if (child.name === 'item') {
      const entry: WebDavEntry | undefined = parseItemNode(child, baseUrl, parentObjectId);
      if (entry !== undefined) {
        result.push(entry);
      }
    }
  }
  return result;
}

function parseContainerNode(node: DlnaXmlNode, parentObjectId: string): WebDavEntry | undefined {
  const objectId: string = node.attr('id').trim();
  if (objectId.length === 0 || objectId === '0' || objectId === parentObjectId) {
    return undefined;
  }
  const title: string = node.textOf('title');
  const entry: WebDavEntry = new WebDavEntry();
  entry.objectId = objectId;
  entry.path = pathForObjectId(objectId);
  entry.name = title.length > 0 ? title : objectId;
  entry.title = title.length > 0 ? title : objectId;
  entry.isDirectory = true;
  return entry;
}

function parseItemNode(node: DlnaXmlNode, baseUrl: string, parentObjectId: string): WebDavEntry | undefined {
  const objectId: string = node.attr('id').trim();
  if (objectId.length === 0 || objectId === parentObjectId) {
    return undefined;
  }
  const resources: DlnaXmlNode[] = node.childrenNamed('res');
  let chosenRes: DlnaXmlNode | undefined = undefined;
  let chosenMime: string = '';
  let chosenUrl: string = '';
  for (let i = 0; i < resources.length; i++) {
    const res: DlnaXmlNode = resources[i];
    const rawUrl: string = res.text.trim();
    if (rawUrl.length === 0) {
      continue;
    }
    const resolved: string = resolveDlnaUrl(baseUrl, rawUrl);
    if (resolved.length === 0) {
      continue;
    }
    const mime: string = parseProtocolInfoMime(res.attr('protocolInfo'));
    if (chosenRes === undefined || (mime.startsWith('audio/') && !chosenMime.startsWith('audio/'))) {
      chosenRes = res;
      chosenMime = mime;
      chosenUrl = resolved;
    }
  }
  if (chosenRes === undefined || chosenUrl.length === 0) {
    return undefined;
  }
  if (!looksLikeAudio(node, chosenMime)) {
    return undefined;
  }
  const title: string = node.textOf('title');
  const fallbackName: string = dlnaFileNameFromUrl(chosenUrl);
  const entry: WebDavEntry = new WebDavEntry();
  entry.objectId = objectId;
  entry.path = pathForObjectId(objectId);
  entry.isDirectory = false;
  entry.resourceUrl = chosenUrl;
  entry.mimeType = chosenMime.length > 0 ? chosenMime : 'audio/mpeg';
  const displayName: string = title.length > 0 ? title
    : (fallbackName.length > 0 ? fallbackName : objectId);
  entry.name = displayName;
  entry.title = title;
  entry.artist = node.textOf('artist').length > 0 ? node.textOf('artist') : node.textOf('creator');
  entry.album = node.textOf('album');
  entry.durationMs = parseDlnaDurationMs(chosenRes.attr('duration'));
  entry.size = parseDlnaPositiveInt(chosenRes.attr('size'));
  const rawArt: string = node.textOf('albumArtURI');
  if (rawArt.length > 0) {
    entry.coverUrl = resolveDlnaUrl(baseUrl, rawArt);
  }
  return entry;
}

/** 解析 SOAP Browse 响应信封；SOAP Fault 或字段缺失时返回 undefined。 */
export function parseDlnaBrowseSoapResponse(xml: string): DlnaBrowseResponse | undefined {
  const root: DlnaXmlNode | undefined = parseDlnaXml(xml);
  if (root === undefined) {
    return undefined;
  }
  if (root.findDescendants('fault').length > 0) {
    return undefined;
  }
  const responses: DlnaXmlNode[] = root.findDescendants('browseResponse');
  if (responses.length === 0) {
    return undefined;
  }
  const responseNode: DlnaXmlNode = responses[0];
  const resultNode: DlnaXmlNode | undefined = responseNode.firstChild('result');
  if (resultNode === undefined) {
    return undefined;
  }
  const resultXml: string = collectNodeText(resultNode).trim();
  const response: DlnaBrowseResponse = new DlnaBrowseResponse();
  response.resultXml = resultXml;
  response.numberReturned = parseDlnaPositiveInt(responseNode.textOf('numberreturned'));
  response.totalMatches = parseDlnaPositiveInt(responseNode.textOf('totalmatches'));
  response.updateId = parseDlnaPositiveInt(responseNode.textOf('updateid'));
  return response;
}

function collectNodeText(node: DlnaXmlNode): string {
  let result: string = node.text;
  for (let i = 0; i < node.children.length; i++) {
    result += collectNodeText(node.children[i]);
  }
  return result;
}

export function extractSoapErrorDetail(xml: string): string {
  const root: DlnaXmlNode | undefined = parseDlnaXml(xml);
  if (root === undefined) {
    return '';
  }
  const codes: DlnaXmlNode[] = root.findDescendants('errorCode');
  const descriptions: DlnaXmlNode[] = root.findDescendants('errorDescription');
  const code: string = codes.length > 0 ? collectNodeText(codes[0]).trim() : '';
  const description: string = descriptions.length > 0 ? collectNodeText(descriptions[0]).trim() : '';
  if (code.length === 0 && description.length === 0) {
    return '';
  }
  return description.length > 0 ? `UPnP ${code} ${description}`.trim() : `UPnP ${code}`;
}

export function dlnaControlUrlValid(url: string): boolean {
  return isValidDlnaDescriptionUrl(url);
}

/** 调试/兜底：检查配置中的控制地址是否仍可解析。 */
export function dlnaConfigHasControlUrl(protocolConfig: string): boolean {
  return dlnaControlUrlValid(parseDlnaConnectionConfig(protocolConfig).controlUrl);
}

/** 资源 URL 是否在允许的 HTTP(S) 范围，避免把 file:// 等地址交给播放器。 */
export function isPlayableDlnaResourceUrl(url: string): boolean {
  const lower: string = url.trim().toLowerCase();
  return lower.startsWith('http://') || lower.startsWith('https://');
}
