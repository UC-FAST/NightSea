import { describe, expect, it } from '@ohos/hypium';
import {
  PROTOCOL_DLNA,
  WebDavConnection,
  WebDavEntry,
  WebDavError,
  WebDavErrorKind
} from '../main/ets/model/WebDavConnection';
import { webDavStableFileKey } from '../main/ets/common/WebDavDedup';
import {
  buildDlnaConnection,
  buildDlnaDraftConnection,
  descriptionUrlForDlnaDraft,
  dlnaConnectionSubtitle,
  isValidDlnaConnection,
  isValidDlnaDescriptionUrl,
  parseDlnaConnectionConfig,
  parseDlnaDeviceDescription,
  parseHttpUrl,
  resolveDlnaUrl,
  serializeDlnaConnectionConfig
} from '../main/ets/service/dlna/DlnaConnectionRules';
import {
  cacheDlnaEntry,
  cacheDlnaEntries,
  clearDlnaCacheForConnection,
  dlnaFolderDisplayName,
  lookupDlnaEntry
} from '../main/ets/service/dlna/DlnaCatalogCache';
import {
  extractSoapErrorDetail,
  isPlayableDlnaResourceUrl,
  parseDidlXml,
  parseDlnaBrowseSoapResponse
} from '../main/ets/service/dlna/DlnaDidlRules';
import {
  buildSsdpSearchMessage,
  buildDlnaDiscoveryCandidate,
  dlnaCandidateEndpoint,
  mergeDlnaDiscoveryCandidate,
  parseSsdpResponse
} from '../main/ets/service/dlna/DlnaDiscoveryRules';
import {
  dlnaDecodedObjectPath,
  dlnaDisplayFileName,
  dlnaDisplayRemotePath,
  dlnaFileNameFromUrl,
  objectIdForPath,
  parseDlnaDurationMs,
  parseDlnaPositiveInt,
  pathForObjectId
} from '../main/ets/service/dlna/DlnaPathRules';
import {
  buildDlnaBrowseEnvelope,
  dlnaSoapAction
} from '../main/ets/service/dlna/DlnaSoapRules';
import { decodeXmlEntities, escapeXmlText, parseDlnaXml } from '../main/ets/service/dlna/DlnaXml';
import {
  filterWebDavUploadConnections,
  isWebDavUploadConnection
} from '../main/ets/service/webdav/WebDavUploadRules';
import { sameWebDavEndpoint } from '../main/ets/service/webdav/WebDavImportRules';
import { WebDavClient } from '../main/ets/service/webdav/WebDavClient';

const DESCRIPTION_XML: string =
  '<?xml version="1.0" encoding="utf-8"?>' +
  '<root xmlns="urn:schemas-upnp-org:device-1-0">' +
  '<specVersion><major>1</major><minor>0</minor></specVersion>' +
  '<device>' +
  '<deviceType>urn:schemas-upnp-org:device:MediaServer:1</deviceType>' +
  '<friendlyName>Mock &amp; Media Server</friendlyName>' +
  '<manufacturer>NightSea</manufacturer>' +
  '<modelName>MockServer</modelName>' +
  '<UDN>uuid:11111111-2222-3333-4444-555555555555</UDN>' +
  '<serviceList>' +
  '<service>' +
  '<serviceType>urn:schemas-upnp-org:service:ContentDirectory:1</serviceType>' +
  '<serviceId>urn:upnp-org:serviceId:ContentDirectory</serviceId>' +
  '<controlURL>/upnp/control/CD</controlURL>' +
  '<eventSubURL>/upnp/event/CD</eventSubURL>' +
  '<SCPDURL>/cd.xml</SCPDURL>' +
  '</service>' +
  '</serviceList>' +
  '</device>' +
  '</root>';

const DIDL_XML: string =
  '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" ' +
  'xmlns:dc="http://purl.org/dc/elements/1.1/" ' +
  'xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">' +
  '<container id="64$1" parentID="0" restricted="1">' +
  '<dc:title>Albums &amp; More</dc:title>' +
  '<upnp:class>object.container</upnp:class>' +
  '</container>' +
  '<item id="64$2" parentID="0" restricted="1">' +
  '<dc:title>Song One</dc:title>' +
  '<upnp:artist>Artist A</upnp:artist>' +
  '<upnp:album>Album A</upnp:album>' +
  '<upnp:class>object.item.audioItem.musicTrack</upnp:class>' +
  '<upnp:albumArtURI>/art/1.jpg</upnp:albumArtURI>' +
  '<res protocolInfo="http-get:*:audio/flac:*" size="12345" duration="0:03:25.500">' +
  'http://192.168.3.14:8200/media/song1.flac</res>' +
  '</item>' +
  '<item id="64$3" parentID="0" restricted="1">' +
  '<dc:title>Video Clip</dc:title>' +
  '<upnp:class>object.item.videoItem</upnp:class>' +
  '<res protocolInfo="http-get:*:video/mp4:*">/v.mp4</res>' +
  '</item>' +
  '<item id="64$4" parentID="0" restricted="1">' +
  '<dc:title>Fallback Song</dc:title>' +
  '<dc:creator>Creator B</dc:creator>' +
  '<upnp:class>object.item.audioItem</upnp:class>' +
  '<res protocolInfo="http-get:*:audio/mpeg:*">media/a.mp3</res>' +
  '</item>' +
  '</DIDL-Lite>';

function buildDescriptionConnection(): WebDavConnection {
  const parsed = parseDlnaDeviceDescription(DESCRIPTION_XML,
    'http://192.168.3.14:8200/desc/device.xml');
  return buildDlnaConnection(parsed.config, 'dlna-1', '');
}

export default function dlnaRulesTest() {
  describe('dlna_rules', () => {
    it('parses_xml_entities_cdata_and_namespaces', 0, () => {
      expect(decodeXmlEntities('A &amp; B &lt;x&gt; &quot;q&quot; &apos;s&apos; &#20013;&#x6587;'))
        .assertEqual('A & B <x> "q" \'s\' 中文');
      const node = parseDlnaXml('<?xml version="1.0"?><!-- c --><root a="1 &amp; 2">' +
        '<dc:title><![CDATA[Raw <Tag> & Text]]></dc:title><empty/></root>');
      expect(node !== undefined).assertTrue();
      expect(node?.name).assertEqual('root');
      expect(node?.attr('a')).assertEqual('1 & 2');
      expect(node?.textOf('title')).assertEqual('Raw <Tag> & Text');
      expect(node?.firstChild('empty') !== undefined).assertTrue();
      expect(parseDlnaXml('')).assertUndefined();
      expect(escapeXmlText('a<b&c"d\'')).assertEqual('a&lt;b&amp;c&quot;d&apos;');
    });

    it('resolves_http_urls_and_relative_references', 0, () => {
      const parsed = parseHttpUrl('http://192.168.3.14:8200/desc/device.xml?x=1');
      expect(parsed !== undefined).assertTrue();
      expect(parsed?.host).assertEqual('192.168.3.14');
      expect(parsed?.port).assertEqual(8200);
      expect(parsed?.useTls).assertFalse();
      expect(parseHttpUrl('ftp://host/a')).assertUndefined();
      expect(parseHttpUrl('http://host:0/a')).assertUndefined();
      expect(resolveDlnaUrl('http://192.168.3.14:8200/desc/device.xml', '/upnp/control/CD'))
        .assertEqual('http://192.168.3.14:8200/upnp/control/CD');
      expect(resolveDlnaUrl('http://192.168.3.14:8200/desc/device.xml', 'ctl'))
        .assertEqual('http://192.168.3.14:8200/desc/ctl');
      expect(resolveDlnaUrl('http://192.168.3.14:8200/desc/device.xml', '../ctl'))
        .assertEqual('http://192.168.3.14:8200/ctl');
      expect(resolveDlnaUrl('https://host:8443/a/desc.xml', 'http://other/b'))
        .assertEqual('http://other/b');
      expect(resolveDlnaUrl('http://192.168.3.14:8200/desc/device.xml', '  '))
        .assertEqual('');
    });

    it('parses_device_description_and_builds_connection', 0, () => {
      const parsed = parseDlnaDeviceDescription(DESCRIPTION_XML,
        'http://192.168.3.14:8200/desc/device.xml');
      expect(parsed.valid).assertTrue();
      expect(parsed.config.udn).assertEqual('uuid:11111111-2222-3333-4444-555555555555');
      expect(parsed.config.friendlyName).assertEqual('Mock & Media Server');
      expect(parsed.config.controlUrl).assertEqual('http://192.168.3.14:8200/upnp/control/CD');
      expect(parsed.config.eventUrl).assertEqual('http://192.168.3.14:8200/upnp/event/CD');
      expect(parsed.config.serviceType)
        .assertEqual('urn:schemas-upnp-org:service:ContentDirectory:1');

      const connection: WebDavConnection = buildDlnaConnection(parsed.config, 'dlna-1', '');
      expect(connection.protocol).assertEqual(PROTOCOL_DLNA);
      expect(connection.name).assertEqual('Mock & Media Server');
      expect(connection.host).assertEqual('192.168.3.14');
      expect(connection.port).assertEqual(8200);
      expect(connection.useTls).assertFalse();
      expect(isValidDlnaConnection(connection)).assertTrue();
      expect(dlnaConnectionSubtitle(connection)).assertEqual('DLNA · http://192.168.3.14:8200');

      const roundTrip = parseDlnaConnectionConfig(serializeDlnaConnectionConfig(parsed.config));
      expect(roundTrip.udn).assertEqual(parsed.config.udn);
      expect(roundTrip.controlUrl).assertEqual(parsed.config.controlUrl);
      expect(parseDlnaConnectionConfig('{broken').udn).assertEqual('');
    });

    it('rejects_descriptions_without_content_directory', 0, () => {
      const missing = parseDlnaDeviceDescription(
        '<root><device><friendlyName>X</friendlyName><UDN>uuid:x</UDN></device></root>',
        'http://host/desc.xml');
      expect(missing.valid).assertFalse();
      const broken = parseDlnaDeviceDescription('<root><device>', 'http://host/desc.xml');
      expect(broken.valid).assertFalse();
    });

    it('validates_and_serializes_dlna_draft', 0, () => {
      const draft: WebDavConnection = buildDlnaDraftConnection(
        'http://192.168.3.14:8200/desc.xml', 'Living Room', '');
      expect(descriptionUrlForDlnaDraft(draft)).assertEqual('http://192.168.3.14:8200/desc.xml');
      expect(isValidDlnaDescriptionUrl('http://192.168.3.14:8200/desc.xml')).assertTrue();
      expect(isValidDlnaDescriptionUrl('https://host/desc.xml')).assertTrue();
      expect(isValidDlnaDescriptionUrl('192.168.3.14:8200')).assertFalse();
      expect(isValidDlnaDescriptionUrl('http://bad host/desc.xml')).assertFalse();
      expect(isValidDlnaDescriptionUrl('')).assertFalse();
    });

    it('maps_object_ids_and_parses_dlna_values', 0, () => {
      expect(pathForObjectId('0')).assertEqual('/');
      expect(pathForObjectId('')).assertEqual('/');
      const path: string = pathForObjectId('64$1/2');
      expect(path.startsWith('/oid/')).assertTrue();
      expect(objectIdForPath(path)).assertEqual('64$1/2');
      expect(objectIdForPath('/')).assertEqual('0');
      expect(objectIdForPath('/webdav/file.mp3')).assertEqual('');
      expect(parseDlnaDurationMs('0:03:25.500')).assertEqual(205500);
      expect(parseDlnaDurationMs('1:02:03')).assertEqual(3723000);
      expect(parseDlnaDurationMs('125.5')).assertEqual(125500);
      expect(parseDlnaDurationMs('bad')).assertEqual(0);
      expect(parseDlnaPositiveInt(' 42 ')).assertEqual(42);
      expect(parseDlnaPositiveInt('-1')).assertEqual(0);
      expect(dlnaFileNameFromUrl('http://host/a/%E6%AD%8C%E6%9B%B2.mp3?x=1'))
        .assertEqual('歌曲.mp3');
    });

    it('decodes_dlna_song_info_paths_for_display', 0, () => {
      const objectId: string = '%2Fdir%2F%E9%8A%80%E3%81%AE%E9%BE%8D.flac';
      const path: string = pathForObjectId(objectId);
      expect(dlnaDecodedObjectPath(path)).assertEqual('/dir/銀の龍.flac');
      expect(dlnaDisplayFileName(path)).assertEqual('銀の龍.flac');
      expect(dlnaDisplayRemotePath(path)).assertEqual('/oid/dir/銀の龍.flac');
      expect(objectIdForPath(path)).assertEqual(objectId);
      expect(dlnaDisplayRemotePath('/normal/歌曲.mp3')).assertEqual('/normal/歌曲.mp3');
      expect(dlnaDisplayFileName('/normal/歌曲.mp3')).assertEqual('');
      const singleEncoded: string = pathForObjectId('%E6%AD%8C%E6%9B%B2.flac');
      expect(dlnaDecodedObjectPath(singleEncoded)).assertEqual('歌曲.flac');
      expect(dlnaDisplayFileName(singleEncoded)).assertEqual('歌曲.flac');
      expect(dlnaDisplayRemotePath(singleEncoded)).assertEqual('/oid/歌曲.flac');
      const plusSpaceId: string = '%2Fdir%2Fa+b.flac';
      const plusSpacePath: string = pathForObjectId(plusSpaceId);
      expect(dlnaDecodedObjectPath(plusSpacePath)).assertEqual('/dir/a b.flac');
      expect(dlnaDisplayFileName(plusSpacePath)).assertEqual('a b.flac');
      expect(dlnaDisplayRemotePath(plusSpacePath)).assertEqual('/oid/dir/a b.flac');
      expect(objectIdForPath(plusSpacePath)).assertEqual(plusSpaceId);
      const literalPlusId: string = '%2Fdir%2Fa%2Bb.flac';
      const literalPlusPath: string = pathForObjectId(literalPlusId);
      expect(dlnaDecodedObjectPath(literalPlusPath)).assertEqual('/dir/a+b.flac');
      expect(dlnaDisplayFileName(literalPlusPath)).assertEqual('a+b.flac');
      expect(dlnaDisplayRemotePath(literalPlusPath)).assertEqual('/oid/dir/a+b.flac');
      const rawSpacePath: string = pathForObjectId('/dir/歌曲 1.flac');
      expect(dlnaDecodedObjectPath(rawSpacePath)).assertEqual('/dir/歌曲 1.flac');
      expect(dlnaDisplayFileName(rawSpacePath)).assertEqual('歌曲 1.flac');
      expect(dlnaDisplayRemotePath(rawSpacePath)).assertEqual('/oid/dir/歌曲 1.flac');
    });

    it('builds_browse_soap_and_parses_response', 0, () => {
      const envelope: string = buildDlnaBrowseEnvelope(
        'urn:schemas-upnp-org:service:ContentDirectory:1', '64$1', 'BrowseDirectChildren', 10, 25);
      expect(envelope.indexOf('<ObjectID>64$1</ObjectID>') >= 0).assertTrue();
      expect(envelope.indexOf('<StartingIndex>10</StartingIndex>') >= 0).assertTrue();
      expect(envelope.indexOf('<RequestedCount>25</RequestedCount>') >= 0).assertTrue();
      expect(dlnaSoapAction('urn:schemas-upnp-org:service:ContentDirectory:1', 'Browse'))
        .assertEqual('"urn:schemas-upnp-org:service:ContentDirectory:1#Browse"');

      const soap: string = '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">' +
        '<s:Body><u:BrowseResponse xmlns:u="urn:schemas-upnp-org:service:ContentDirectory:1">' +
        `<Result>${escapeXmlText(DIDL_XML)}</Result>` +
        '<NumberReturned>3</NumberReturned>' +
        '<TotalMatches>5</TotalMatches>' +
        '<UpdateID>7</UpdateID>' +
        '</u:BrowseResponse></s:Body></s:Envelope>';
      const response = parseDlnaBrowseSoapResponse(soap);
      expect(response !== undefined).assertTrue();
      expect(response?.numberReturned).assertEqual(3);
      expect(response?.totalMatches).assertEqual(5);
      expect(response?.updateId).assertEqual(7);
      const entries: WebDavEntry[] = parseDidlXml(response?.resultXml ?? '',
        'http://192.168.3.14:8200/desc/device.xml', '0');
      expect(entries.length).assertEqual(3);
      expect(entries[0].isDirectory).assertTrue();
      expect(entries[0].name).assertEqual('Albums & More');
      expect(entries[0].objectId).assertEqual('64$1');
      expect(entries[0].path).assertEqual(pathForObjectId('64$1'));

      expect(entries[1].isDirectory).assertFalse();
      expect(entries[1].name).assertEqual('Song One');
      expect(entries[1].artist).assertEqual('Artist A');
      expect(entries[1].album).assertEqual('Album A');
      expect(entries[1].mimeType).assertEqual('audio/flac');
      expect(entries[1].size).assertEqual(12345);
      expect(entries[1].durationMs).assertEqual(205500);
      expect(entries[1].resourceUrl)
        .assertEqual('http://192.168.3.14:8200/media/song1.flac');
      expect(entries[1].coverUrl).assertEqual('http://192.168.3.14:8200/art/1.jpg');

      expect(entries[2].artist).assertEqual('Creator B');
      expect(entries[2].resourceUrl).assertEqual('http://192.168.3.14:8200/desc/media/a.mp3');
      expect(isPlayableDlnaResourceUrl(entries[2].resourceUrl)).assertTrue();
      expect(isPlayableDlnaResourceUrl('file:///a.mp3')).assertFalse();
    });

    it('filters_non_audio_items_and_parses_soap_fault', 0, () => {
      const entries: WebDavEntry[] = parseDidlXml(DIDL_XML,
        'http://192.168.3.14:8200/desc/device.xml', '0');
      for (let i = 0; i < entries.length; i++) {
        expect(entries[i].name !== 'Video Clip').assertTrue();
        expect(entries[i].objectId !== '64$3').assertTrue();
      }
      const fault: string = '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">' +
        '<s:Body><s:Fault><faultcode>s:Client</faultcode><faultstring>UPnPError</faultstring>' +
        '<detail><UPnPError xmlns="urn:schemas-upnp-org:control-1-0">' +
        '<errorCode>701</errorCode><errorDescription>No such object</errorDescription>' +
        '</UPnPError></detail></s:Fault></s:Body></s:Envelope>';
      expect(parseDlnaBrowseSoapResponse(fault)).assertUndefined();
      expect(extractSoapErrorDetail(fault)).assertEqual('UPnP 701 No such object');
      expect(parseDlnaBrowseSoapResponse('<not-xml')).assertUndefined();
    });

    it('builds_and_parses_ssdp_messages_and_candidates', 0, () => {
      const message: string = buildSsdpSearchMessage(
        'urn:schemas-upnp-org:device:MediaServer:1', 2);
      expect(message.indexOf('M-SEARCH * HTTP/1.1') === 0).assertTrue();
      expect(message.indexOf('MAN: "ssdp:discover"') > 0).assertTrue();
      expect(message.indexOf('ST: urn:schemas-upnp-org:device:MediaServer:1') > 0).assertTrue();

      const response: string = 'HTTP/1.1 200 OK\r\n' +
        'CACHE-CONTROL: max-age=1800\r\n' +
        'LOCATION: http://192.168.3.14:8200/desc.xml\r\n' +
        'ST: urn:schemas-upnp-org:device:MediaServer:1\r\n' +
        'USN: uuid:abc::urn:schemas-upnp-org:device:MediaServer:1\r\n\r\n';
      const parsed = parseSsdpResponse(response);
      expect(parsed !== undefined).assertTrue();
      expect(parsed?.location).assertEqual('http://192.168.3.14:8200/desc.xml');
      expect(parsed?.usn).assertEqual('uuid:abc::urn:schemas-upnp-org:device:MediaServer:1');
      expect(parseSsdpResponse('NOTIFY * HTTP/1.1\r\nLOCATION: http://host/d.xml\r\n\r\n'))
        .assertUndefined();
      expect(parseSsdpResponse('HTTP/1.1 200 OK\r\nST: x\r\n\r\n')).assertUndefined();
      expect(parseSsdpResponse('HTTP/1.1 404 Not Found\r\nLOCATION: http://host/d.xml\r\n\r\n'))
        .assertUndefined();

      const first = buildDlnaDiscoveryCandidate('uuid:abc', 'Server', 'Maker', 'Model',
        'http://192.168.3.14:8200/desc.xml', 'http://192.168.3.14:8200/ctl', '192.168.3.14', 8200,
        false);
      const renamed = buildDlnaDiscoveryCandidate('uuid:abc', 'Server 2', 'Maker', 'Model',
        'http://192.168.3.14:8200/desc.xml', 'http://192.168.3.14:8200/ctl', '192.168.3.14', 8200,
        false);
      const other = buildDlnaDiscoveryCandidate('uuid:def', 'Other', '', '',
        'http://192.168.3.14:8201/desc.xml', 'http://192.168.3.14:8201/ctl', '192.168.3.14', 8201,
        false);
      let merged = mergeDlnaDiscoveryCandidate([], first);
      merged = mergeDlnaDiscoveryCandidate(merged, other);
      merged = mergeDlnaDiscoveryCandidate(merged, renamed);
      expect(merged.length).assertEqual(2);
      expect(merged[1].name).assertEqual('Server 2');
      expect(dlnaCandidateEndpoint(other)).assertEqual('http://192.168.3.14:8201/desc.xml');
    });

    it('caches_dlna_entries_and_resolves_webdav_client_dispatch', 0, () => {
      const connection: WebDavConnection = buildDescriptionConnection();
      clearDlnaCacheForConnection(connection.id);
      const entries: WebDavEntry[] = parseDidlXml(DIDL_XML,
        'http://192.168.3.14:8200/desc/device.xml', '0');
      cacheDlnaEntries(connection.id, entries);
      expect(dlnaFolderDisplayName(connection.id, entries[0].path)).assertEqual('Albums & More');
      expect(lookupDlnaEntry(connection.id, entries[1].path)?.resourceUrl)
        .assertEqual('http://192.168.3.14:8200/media/song1.flac');
      const client: WebDavClient = new WebDavClient(connection, '');
      const source = client.streamSource(entries[1].path);
      expect(source.url).assertEqual('http://192.168.3.14:8200/media/song1.flac');
      expect(source.headers.Authorization === undefined).assertTrue();

      let uncachedFailed: boolean = false;
      try {
        client.streamSource('/oid/unknown');
      } catch (err) {
        uncachedFailed = err instanceof WebDavError && err.kind === WebDavErrorKind.PROTOCOL;
      }
      expect(uncachedFailed).assertTrue();

      const extra: WebDavEntry = new WebDavEntry();
      extra.path = '/oid/extra';
      extra.isDirectory = true;
      extra.name = 'Extra';
      cacheDlnaEntry(connection.id, extra);
      expect(dlnaFolderDisplayName(connection.id, '/oid/extra')).assertEqual('Extra');
      clearDlnaCacheForConnection(connection.id);
      expect(lookupDlnaEntry(connection.id, entries[1].path)).assertUndefined();
    });

    it('filters_dlna_from_upload_targets_and_dedups_by_udn', 0, () => {
      const dlna: WebDavConnection = buildDescriptionConnection();
      const webdav: WebDavConnection = new WebDavConnection();
      webdav.id = 'w1';
      webdav.host = '192.168.3.14';
      webdav.port = 8080;
      expect(isWebDavUploadConnection(dlna)).assertFalse();
      expect(isWebDavUploadConnection(webdav)).assertTrue();
      const filtered: WebDavConnection[] = filterWebDavUploadConnections([dlna, webdav]);
      expect(filtered.length).assertEqual(1);
      expect(filtered[0].id).assertEqual('w1');

      const dlnaOtherId: WebDavConnection = buildDescriptionConnection();
      dlnaOtherId.id = 'dlna-2';
      dlnaOtherId.host = '10.0.2.2';
      expect(webDavStableFileKey(dlna, '/', '/oid/64$2'))
        .assertEqual(webDavStableFileKey(dlnaOtherId, '/', '/oid/64$2'));
      const webdavKey: string = webDavStableFileKey(webdav, '/', '/a.mp3');
      expect(webdavKey.indexOf('webdav-like') < 0).assertTrue();
      expect(sameWebDavEndpoint(dlna, dlnaOtherId)).assertTrue();
      dlnaOtherId.name = 'Renamed';
      expect(sameWebDavEndpoint(dlna, dlnaOtherId)).assertFalse();
    });
  });
}
