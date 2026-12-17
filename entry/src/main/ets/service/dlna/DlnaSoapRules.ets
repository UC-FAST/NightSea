import { escapeXmlText } from './DlnaXml';

export const DLNA_BROWSE_DIRECT_CHILDREN: string = 'BrowseDirectChildren';
export const DLNA_BROWSE_METADATA: string = 'BrowseMetadata';

export function buildDlnaBrowseEnvelope(serviceType: string, objectId: string, browseFlag: string,
  startingIndex: number, requestedCount: number): string {
  const service: string = serviceType.trim().length > 0
    ? serviceType.trim() : 'urn:schemas-upnp-org:service:ContentDirectory:1';
  const safeObjectId: string = escapeXmlText(objectId.length > 0 ? objectId : '0');
  const start: number = Math.max(0, Math.floor(startingIndex));
  const count: number = Math.max(0, Math.floor(requestedCount));
  return '<?xml version="1.0" encoding="utf-8"?>' +
    '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" ' +
    's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">' +
    '<s:Body>' +
    `<u:Browse xmlns:u="${escapeXmlText(service)}">` +
    `<ObjectID>${safeObjectId}</ObjectID>` +
    `<BrowseFlag>${escapeXmlText(browseFlag)}</BrowseFlag>` +
    '<Filter>dc:title,dc:creator,upnp:artist,upnp:album,upnp:albumArtURI,upnp:class,res,res@size,res@duration,res@protocolInfo</Filter>' +
    `<StartingIndex>${start}</StartingIndex>` +
    `<RequestedCount>${count}</RequestedCount>` +
    '<SortCriteria></SortCriteria>' +
    '</u:Browse>' +
    '</s:Body>' +
    '</s:Envelope>';
}

export function dlnaSoapAction(serviceType: string, action: string): string {
  const service: string = serviceType.trim().length > 0
    ? serviceType.trim() : 'urn:schemas-upnp-org:service:ContentDirectory:1';
  return `"${service}#${action}"`;
}

/** SOAP Browse 响应正文；resultXml 为 Result 字段里解码后的 DIDL-Lite 文本。 */
export class DlnaBrowseResponse {
  resultXml: string = '';
  numberReturned: number = 0;
  totalMatches: number = 0;
  updateId: number = 0;
}
