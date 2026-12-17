import { describe, expect, it } from '@ohos/hypium';
import {
  buildDiscoveryCandidate,
  buildDiscoveryPrefill,
  discoveryCandidateEndpoint,
  discoveryInstanceKey,
  isSupportedWebDavServiceType,
  mergeDiscoveryCandidate,
  normalizeDiscoveryServiceType,
  pickDiscoveryTxtPath,
  removeDiscoveryCandidate,
  serviceTypeUsesTls,
  WEBDAV_TCP_SERVICE_TYPE,
  WEBDAV_TLS_TCP_SERVICE_TYPE,
  WebDavDiscoveryAttribute,
  WebDavDiscoveryCandidate,
  WebDavDiscoveryPrefill,
  WebDavDiscoveryRecord
} from '../main/ets/service/webdav/WebDavDiscoveryRules';

function makeDiscoveryAttribute(key: string, value: string): WebDavDiscoveryAttribute {
  const attribute: WebDavDiscoveryAttribute = new WebDavDiscoveryAttribute();
  attribute.key = key;
  attribute.value = value;
  return attribute;
}

function makeDiscoveryRecord(serviceType: string, serviceName: string, host: string, port: number,
  attributes: WebDavDiscoveryAttribute[] = []): WebDavDiscoveryRecord {
  const record: WebDavDiscoveryRecord = new WebDavDiscoveryRecord();
  record.serviceType = serviceType;
  record.serviceName = serviceName;
  record.host = host;
  record.port = port;
  record.attributes = attributes;
  return record;
}

function makeDiscoveryCandidate(serviceType: string, serviceName: string, host: string, port: number,
  attributes: WebDavDiscoveryAttribute[] = []): WebDavDiscoveryCandidate {
  const candidate: WebDavDiscoveryCandidate | undefined =
    buildDiscoveryCandidate(makeDiscoveryRecord(serviceType, serviceName, host, port, attributes));
  if (candidate === undefined) {
    throw new Error('expected discovery candidate');
  }
  return candidate;
}

export default function webDavDiscoveryRulesTest() {
  describe('webdav_discovery_rules', () => {
    it('normalizes_and_validates_service_types', 0, () => {
      expect(normalizeDiscoveryServiceType(' _WebDAV._TCP. ')).assertEqual(WEBDAV_TCP_SERVICE_TYPE);
      expect(normalizeDiscoveryServiceType('_WEBDAVS._TCP..')).assertEqual(WEBDAV_TLS_TCP_SERVICE_TYPE);
      expect(normalizeDiscoveryServiceType('')).assertEqual('');
      expect(isSupportedWebDavServiceType('_webdav._tcp')).assertTrue();
      expect(isSupportedWebDavServiceType('_webdavs._tcp.')).assertTrue();
      expect(isSupportedWebDavServiceType('_smb._tcp')).assertFalse();
      expect(isSupportedWebDavServiceType('_http._tcp')).assertFalse();
      expect(isSupportedWebDavServiceType('')).assertFalse();
      expect(serviceTypeUsesTls('_webdavs._tcp.')).assertTrue();
      expect(serviceTypeUsesTls('_webdav._tcp')).assertFalse();
      expect(serviceTypeUsesTls('_smb._tcp')).assertFalse();
    });

    it('builds_stable_instance_keys', 0, () => {
      expect(discoveryInstanceKey('_WEBDAV._TCP.', ' MyNAS '))
        .assertEqual(discoveryInstanceKey('_webdav._tcp', 'MyNAS'));
      expect(discoveryInstanceKey('_webdav._tcp', 'MyNAS') ===
        discoveryInstanceKey('_webdav._tcp', 'Other')).assertFalse();
      expect(discoveryInstanceKey('_webdav._tcp', 'MyNAS') ===
        discoveryInstanceKey('_webdavs._tcp', 'MyNAS')).assertFalse();
    });

    it('picks_txt_path_with_fallback', 0, () => {
      expect(pickDiscoveryTxtPath([])).assertEqual('/');
      expect(pickDiscoveryTxtPath([makeDiscoveryAttribute('path', '/webdav')])).assertEqual('/webdav');
      expect(pickDiscoveryTxtPath([makeDiscoveryAttribute('Path', 'dav')])).assertEqual('/dav');
      expect(pickDiscoveryTxtPath([makeDiscoveryAttribute('path', '')])).assertEqual('/');
      expect(pickDiscoveryTxtPath([makeDiscoveryAttribute('path', '/a//b/')])).assertEqual('/a/b');
      expect(pickDiscoveryTxtPath([makeDiscoveryAttribute('path', '/a/../b')])).assertEqual('/b');
      expect(pickDiscoveryTxtPath([
        makeDiscoveryAttribute('path', ''),
        makeDiscoveryAttribute('path', 'nested')
      ])).assertEqual('/nested');
    });

    it('builds_candidate_from_record', 0, () => {
      const candidate: WebDavDiscoveryCandidate =
        makeDiscoveryCandidate('_webdav._tcp', 'NAS', '192.168.1.10', 5005);
      expect(candidate.instanceKey).assertEqual(discoveryInstanceKey('_webdav._tcp', 'NAS'));
      expect(candidate.serviceType).assertEqual('_webdav._tcp');
      expect(candidate.name).assertEqual('NAS');
      expect(candidate.host).assertEqual('192.168.1.10');
      expect(candidate.port).assertEqual(5005);
      expect(candidate.useTls).assertFalse();
      expect(candidate.rootPath).assertEqual('/');
      expect(discoveryCandidateEndpoint(candidate)).assertEqual('http://192.168.1.10:5005/');

      const tlsCandidate: WebDavDiscoveryCandidate = makeDiscoveryCandidate('_webdavs._tcp.',
        'Home NAS', 'nas.local', 5006, [makeDiscoveryAttribute('path', 'dav')]);
      expect(tlsCandidate.serviceType).assertEqual('_webdavs._tcp');
      expect(tlsCandidate.useTls).assertTrue();
      expect(tlsCandidate.rootPath).assertEqual('/dav');
      expect(discoveryCandidateEndpoint(tlsCandidate)).assertEqual('https://nas.local:5006/dav');

      const unnamed: WebDavDiscoveryCandidate =
        makeDiscoveryCandidate('_webdav._tcp', '  ', 'nas.local', 80);
      expect(unnamed.name).assertEqual('nas.local');
      expect(discoveryCandidateEndpoint(unnamed)).assertEqual('http://nas.local:80/');

      const ipv6: WebDavDiscoveryCandidate =
        makeDiscoveryCandidate('_webdav._tcp', 'IPv6', 'fe80::1', 5005);
      expect(discoveryCandidateEndpoint(ipv6)).assertEqual('http://[fe80::1]:5005/');
    });

    it('rejects_invalid_records', 0, () => {
      expect(buildDiscoveryCandidate(makeDiscoveryRecord('_smb._tcp', 'NAS', '192.168.1.10', 445))
        === undefined).assertTrue();
      expect(buildDiscoveryCandidate(makeDiscoveryRecord('_webdav._tcp', 'NAS', '', 5005))
        === undefined).assertTrue();
      expect(buildDiscoveryCandidate(makeDiscoveryRecord('_webdav._tcp', 'NAS', 'bad host', 5005))
        === undefined).assertTrue();
      expect(buildDiscoveryCandidate(makeDiscoveryRecord('_webdav._tcp', 'NAS', 'nas.local', 0))
        === undefined).assertTrue();
      expect(buildDiscoveryCandidate(makeDiscoveryRecord('_webdav._tcp', 'NAS', 'nas.local', 70000))
        === undefined).assertTrue();
      expect(buildDiscoveryCandidate(makeDiscoveryRecord('_webdav._tcp', 'NAS', 'nas.local', Number.NaN))
        === undefined).assertTrue();
    });

    it('merges_dedupes_and_sorts_candidates', 0, () => {
      const beta: WebDavDiscoveryCandidate =
        makeDiscoveryCandidate('_webdav._tcp', 'beta', '192.168.1.20', 5005);
      const alpha: WebDavDiscoveryCandidate =
        makeDiscoveryCandidate('_webdav._tcp', 'alpha', '192.168.1.10', 5005);
      let list: WebDavDiscoveryCandidate[] = [];
      list = mergeDiscoveryCandidate(list, beta);
      list = mergeDiscoveryCandidate(list, alpha);
      expect(list.length).assertEqual(2);
      expect(list[0].name).assertEqual('alpha');
      expect(list[1].name).assertEqual('beta');

      const updated: WebDavDiscoveryCandidate =
        makeDiscoveryCandidate('_webdav._tcp', 'beta', '192.168.1.21', 5006);
      const before: WebDavDiscoveryCandidate[] = list.slice();
      const merged: WebDavDiscoveryCandidate[] = mergeDiscoveryCandidate(list, updated);
      expect(merged.length).assertEqual(2);
      expect(merged[1].host).assertEqual('192.168.1.21');
      expect(merged[1].port).assertEqual(5006);
      expect(before[1].host).assertEqual('192.168.1.20');
      expect(list[1].host).assertEqual('192.168.1.20');

      const sameNameOtherType: WebDavDiscoveryCandidate =
        makeDiscoveryCandidate('_webdavs._tcp', 'alpha', '192.168.1.10', 5006);
      const both: WebDavDiscoveryCandidate[] = mergeDiscoveryCandidate(list, sameNameOtherType);
      expect(both.length).assertEqual(3);

      const removed: WebDavDiscoveryCandidate[] = removeDiscoveryCandidate(both, alpha.instanceKey);
      expect(removed.length).assertEqual(2);
      expect(removed[0].instanceKey === alpha.instanceKey).assertFalse();
      const unchanged: WebDavDiscoveryCandidate[] = removeDiscoveryCandidate(removed, 'missing-key');
      expect(unchanged.length).assertEqual(2);
    });

    it('builds_prefill_keeping_manual_fields', 0, () => {
      const candidate: WebDavDiscoveryCandidate = makeDiscoveryCandidate('_webdavs._tcp', 'NAS',
        '192.168.1.10', 5006, [makeDiscoveryAttribute('path', 'dav')]);

      const empty: WebDavDiscoveryPrefill = buildDiscoveryPrefill(candidate, '', '');
      expect(empty.name).assertEqual('NAS');
      expect(empty.host).assertEqual('192.168.1.10');
      expect(empty.port).assertEqual(5006);
      expect(empty.useTls).assertTrue();
      expect(empty.rootPath).assertEqual('/dav');

      const keepName: WebDavDiscoveryPrefill = buildDiscoveryPrefill(candidate, 'My NAS', '/music');
      expect(keepName.name).assertEqual('My NAS');
      expect(keepName.rootPath).assertEqual('/dav');

      const rootCandidate: WebDavDiscoveryCandidate = makeDiscoveryCandidate('_webdav._tcp', 'NAS',
        '192.168.1.10', 5005);
      const keepPath: WebDavDiscoveryPrefill = buildDiscoveryPrefill(rootCandidate, 'My NAS', '/music');
      expect(keepPath.name).assertEqual('My NAS');
      expect(keepPath.rootPath).assertEqual('/music');
      expect(keepPath.useTls).assertFalse();

      const noNameNoPath: WebDavDiscoveryPrefill =
        buildDiscoveryPrefill(rootCandidate, '   ', '   ');
      expect(noNameNoPath.name).assertEqual('NAS');
      expect(noNameNoPath.rootPath).assertEqual('/');
    });
  });
}
