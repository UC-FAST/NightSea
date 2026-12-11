import { describe, expect, it } from '@ohos/hypium';
import { WebDavEntry } from '../main/ets/model/WebDavConnection';
import {
  buildPropfindBody,
  decodeXmlEntities,
  parseWebDavMultiStatus,
  parseXmlEvents,
  WebDavXmlEvent
} from '../main/ets/service/webdav/WebDavXml';

const BASE_URL: string = 'http://192.168.1.10/dav/';

function multiStatus(body: string): string {
  return '<?xml version="1.0" encoding="utf-8"?>' +
    '<D:multistatus xmlns:D="DAV:">' + body + '</D:multistatus>';
}

function response(href: string, props: string, status: string = 'HTTP/1.1 200 OK'): string {
  return '<D:response><D:href>' + href + '</D:href>' +
    '<D:propstat><D:prop>' + props + '</D:prop><D:status>' + status + '</D:status></D:propstat>' +
    '</D:response>';
}

export default function webDavXmlTest() {
  describe('web_dav_xml', () => {
    it('parses_xml_events_and_entities', 0, () => {
      const events: WebDavXmlEvent[] = parseXmlEvents(
        '<a><!--x--><b>1</b><c/><![CDATA[2]]></a>');
      expect(events.length).assertEqual(8);
      expect(events[0].name).assertEqual('a');
      expect(events[2].text).assertEqual('1');
      expect(decodeXmlEntities('a&amp;b&lt;c&#65;&#x42;')).assertEqual('a&b<cAB');
    });

    it('builds_propfind_body', 0, () => {
      const body: string = buildPropfindBody();
      expect(body.indexOf('propfind') >= 0).assertTrue();
      expect(body.indexOf('resourcetype') >= 0).assertTrue();
      expect(body.indexOf('getcontentlength') >= 0).assertTrue();
    });

    it('parses_multi_status_and_filters_entries', 0, () => {
      const xml: string = multiStatus(
        response('/dav/Music/', '<D:resourcetype><D:collection/></D:resourcetype>') +
          response('/dav/Music/Album%201/',
            '<D:resourcetype><D:collection/></D:resourcetype>') +
          response('/dav/Music/Album%201/song.mp3',
            '<D:resourcetype/>' +
              '<D:getcontentlength>12345</D:getcontentlength>' +
              '<D:getlastmodified>Mon, 01 Jan 2024 00:00:00 GMT</D:getlastmodified>' +
              '<D:getcontenttype>audio/mpeg</D:getcontenttype>') +
          response('/dav/Music/readme.txt', '<D:resourcetype/>' +
            '<D:getcontentlength>10</D:getcontentlength>'));
      const entries: WebDavEntry[] = parseWebDavMultiStatus(xml, BASE_URL, '/Music');
      expect(entries.length).assertEqual(2);
      expect(entries[0].name).assertEqual('Album 1');
      expect(entries[0].isDirectory).assertTrue();
      expect(entries[0].path).assertEqual('/Music/Album 1');
      expect(entries[1].name).assertEqual('song.mp3');
      expect(entries[1].isDirectory).assertFalse();
      expect(entries[1].path).assertEqual('/Music/Album 1/song.mp3');
      expect(entries[1].size).assertEqual(12345);
      expect(entries[1].mimeType).assertEqual('audio/mpeg');
      expect(entries[1].modifiedAt > 0).assertTrue();
    });

    it('supports_lowercase_and_default_namespace', 0, () => {
      const xml: string = '<?xml version="1.0"?>' +
        '<multistatus xmlns="DAV:">' +
        '<response><href>/dav/Music/a.flac</href>' +
        '<propstat><prop><getcontentlength>99</getcontentlength></prop>' +
        '<status>HTTP/1.1 200 OK</status></propstat></response>' +
        '</multistatus>';
      const entries: WebDavEntry[] = parseWebDavMultiStatus(xml, BASE_URL, '/Music');
      expect(entries.length).assertEqual(1);
      expect(entries[0].name).assertEqual('a.flac');
      expect(entries[0].size).assertEqual(99);
    });

    it('skips_404_propstat', 0, () => {
      const xml: string = multiStatus(
        response('/dav/Music/missing.mp3', '<D:getcontentlength/>', 'HTTP/1.1 404 Not Found') +
          response('/dav/Music/ok.mp3', '<D:getcontentlength>1</D:getcontentlength>'));
      const entries: WebDavEntry[] = parseWebDavMultiStatus(xml, BASE_URL, '/Music');
      expect(entries.length).assertEqual(1);
      expect(entries[0].name).assertEqual('ok.mp3');
    });

    it('returns_empty_for_malformed_xml', 0, () => {
      expect(parseWebDavMultiStatus('', BASE_URL, '/Music').length).assertEqual(0);
      expect(parseWebDavMultiStatus('<D:multistatus><D:response>', BASE_URL, '/Music').length)
        .assertEqual(0);
    });
  });
}
