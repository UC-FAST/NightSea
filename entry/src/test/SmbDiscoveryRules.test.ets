import { describe, expect, it } from '@ohos/hypium';
import {
  buildSmbDiscoveryCandidate,
  buildSmbDiscoveryPrefill,
  intToIpv4,
  ipv4SubnetProbeTargets,
  mergeSmbDiscoveryCandidate,
  normalizeSmbMdnsServiceType,
  parseIpv4ToInt,
  removeSmbDiscoveryCandidate,
  SMB_DISCOVERY_PORT,
  SMB_MDNS_SERVICE_TYPE,
  smbDiscoveryCandidateEndpoint,
  SmbDiscoveryCandidate,
  SmbDiscoveryPrefill
} from '../main/ets/service/smb/SmbDiscoveryRules';

export default function smbDiscoveryRulesTest() {
  describe('SmbDiscoveryRules', () => {
    it('builds_candidate_and_normalizes_service_type', 0, () => {
      expect(normalizeSmbMdnsServiceType(' _SMB._TCP. ')).assertEqual(SMB_MDNS_SERVICE_TYPE);
      const fallback = buildSmbDiscoveryCandidate('', 'nas.local', 0, true);
      expect(fallback !== undefined).assertTrue();
      if (fallback !== undefined) {
        expect(fallback.name).assertEqual('nas.local');
        expect(fallback.host).assertEqual('nas.local');
        expect(fallback.port).assertEqual(SMB_DISCOVERY_PORT);
        expect(fallback.fromMdns).assertTrue();
        expect(fallback.instanceKey).assertEqual('smb\u0000nas.local:445');
        expect(smbDiscoveryCandidateEndpoint(fallback)).assertEqual('smb://nas.local:445');
      }
      expect(buildSmbDiscoveryCandidate('NAS', '', 445, true) === undefined).assertTrue();
      expect(buildSmbDiscoveryCandidate('NAS', 'nas host', 445, true) === undefined).assertTrue();
      expect(buildSmbDiscoveryCandidate('NAS', 'nas.local', 70000, true) === undefined).assertTrue();
    });

    it('merges_mdns_and_probe_candidates_by_host_port', 0, () => {
      let list: SmbDiscoveryCandidate[] = [];
      const probe = buildSmbDiscoveryCandidate('192.168.1.10', '192.168.1.10', 445, false);
      const mdns = buildSmbDiscoveryCandidate('Living Room NAS', '192.168.1.10', 445, true);
      expect(probe !== undefined).assertTrue();
      expect(mdns !== undefined).assertTrue();
      if (probe === undefined || mdns === undefined) {
        return;
      }
      list = mergeSmbDiscoveryCandidate(list, probe);
      list = mergeSmbDiscoveryCandidate(list, mdns);
      expect(list.length).assertEqual(1);
      expect(list[0].name).assertEqual('Living Room NAS');
      expect(list[0].fromMdns).assertTrue();
      const probeAgain = buildSmbDiscoveryCandidate('192.168.1.10', '192.168.1.10', 445, false);
      if (probeAgain !== undefined) {
        list = mergeSmbDiscoveryCandidate(list, probeAgain);
      }
      expect(list.length).assertEqual(1);
      expect(list[0].name).assertEqual('Living Room NAS');

      const renamed = buildSmbDiscoveryCandidate('Den NAS', '192.168.1.10', 445, true);
      if (renamed !== undefined) {
        list = mergeSmbDiscoveryCandidate(list, renamed);
      }
      expect(list.length).assertEqual(1);
      expect(list[0].name).assertEqual('Den NAS');
      expect(smbDiscoveryCandidateEndpoint(list[0])).assertEqual('smb://192.168.1.10:445');

      const ipv6 = buildSmbDiscoveryCandidate('v6', 'fe80::1', 1445, true);
      if (ipv6 !== undefined) {
        expect(smbDiscoveryCandidateEndpoint(ipv6)).assertEqual('smb://[fe80::1]:1445');
        list = mergeSmbDiscoveryCandidate(list, ipv6);
      }
      expect(list.length).assertEqual(2);
      const removed: SmbDiscoveryCandidate[] =
        removeSmbDiscoveryCandidate(list, list[0].instanceKey);
      expect(removed.length).assertEqual(1);
      expect(list.length).assertEqual(2);
    });

    it('computes_bounded_ipv4_probe_targets', 0, () => {
      const slash24: string[] = ipv4SubnetProbeTargets('192.168.1.10', 24);
      expect(slash24.length).assertEqual(253);
      expect(slash24[0]).assertEqual('192.168.1.1');
      expect(slash24[252]).assertEqual('192.168.1.254');
      expect(slash24.indexOf('192.168.1.10')).assertEqual(-1);

      const slash28: string[] = ipv4SubnetProbeTargets('192.168.1.10', 28);
      expect(slash28.length).assertEqual(13);
      expect(slash28[0]).assertEqual('192.168.1.1');
      expect(slash28[12]).assertEqual('192.168.1.14');
      expect(slash28.indexOf('192.168.1.10')).assertEqual(-1);

      const slash16: string[] = ipv4SubnetProbeTargets('10.1.2.3', 16);
      expect(slash16.length).assertEqual(253);
      expect(slash16[0]).assertEqual('10.1.2.1');
      expect(slash16[252]).assertEqual('10.1.2.254');

      expect(ipv4SubnetProbeTargets('192.168.1.10', 31).length).assertEqual(0);
      expect(ipv4SubnetProbeTargets('192.168.1.10', -1).length).assertEqual(0);
      expect(ipv4SubnetProbeTargets('192.168.1', 24).length).assertEqual(0);
      expect(ipv4SubnetProbeTargets('127.0.0.1', 24).length).assertEqual(0);

      expect(parseIpv4ToInt('192.168.1.10')).assertEqual(3232235786);
      expect(intToIpv4(3232235786)).assertEqual('192.168.1.10');
      expect(parseIpv4ToInt('192.168.01.1') === undefined).assertTrue();
      expect(parseIpv4ToInt('256.1.1.1') === undefined).assertTrue();
      expect(intToIpv4(-1)).assertEqual('');
      expect(intToIpv4(4294967296)).assertEqual('');
    });

    it('builds_smb_discovery_prefill', 0, () => {
      const candidate = buildSmbDiscoveryCandidate('NAS', '192.168.1.20', 445, true);
      expect(candidate !== undefined).assertTrue();
      if (candidate === undefined) {
        return;
      }
      const fillDefault: SmbDiscoveryPrefill = buildSmbDiscoveryPrefill(candidate, '');
      expect(fillDefault.name).assertEqual('NAS');
      expect(fillDefault.host).assertEqual('192.168.1.20');
      expect(fillDefault.portText).assertEqual('');
      const fillKeepName: SmbDiscoveryPrefill = buildSmbDiscoveryPrefill(candidate, 'My NAS');
      expect(fillKeepName.name).assertEqual('My NAS');
      const custom = buildSmbDiscoveryCandidate('NAS', '192.168.1.21', 1445, true);
      if (custom !== undefined) {
        const fillCustom: SmbDiscoveryPrefill = buildSmbDiscoveryPrefill(custom, '');
        expect(fillCustom.portText).assertEqual('1445');
      }
    });
  });
}
