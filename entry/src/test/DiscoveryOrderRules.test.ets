import { describe, expect, it } from '@ohos/hypium';
import {
  appendDiscoveryOrder,
  dlnaDiscoveryOrderKey,
  resolveDiscoveryOrder,
  webdavDiscoveryOrderKey
} from '../main/ets/service/webdav/DiscoveryOrderRules';

export default function discoveryOrderRulesTest() {
  describe('DiscoveryOrderRules', () => {
    it('prefixes_webdav_and_dlna_order_keys', 0, () => {
      expect(webdavDiscoveryOrderKey('instance-a')).assertEqual('webdav:instance-a');
      expect(dlnaDiscoveryOrderKey('uuid:abc')).assertEqual('dlna:uuid:abc');
    });

    it('appends_only_new_keys_and_preserves_existing_order', 0, () => {
      const current: string[] = ['webdav:a', 'dlna:x'];
      const arrived: string[] = ['dlna:x', 'webdav:b', 'dlna:y', 'webdav:b'];
      const next: string[] = appendDiscoveryOrder(current, arrived);
      expect(next.length).assertEqual(4);
      expect(next[0]).assertEqual('webdav:a');
      expect(next[1]).assertEqual('dlna:x');
      expect(next[2]).assertEqual('webdav:b');
      expect(next[3]).assertEqual('dlna:y');
      expect(current.length).assertEqual(2);
    });

    it('resolves_recorded_order_and_appends_missing_candidates', 0, () => {
      const order: string[] = ['dlna:gone', 'webdav:b', 'dlna:x', 'webdav:b'];
      const webdavKeys: string[] = ['webdav:a', 'webdav:b'];
      const dlnaKeys: string[] = ['dlna:x', 'dlna:y'];
      const resolved: string[] = resolveDiscoveryOrder(order, webdavKeys, dlnaKeys);
      expect(resolved.length).assertEqual(4);
      expect(resolved[0]).assertEqual('webdav:b');
      expect(resolved[1]).assertEqual('dlna:x');
      expect(resolved[2]).assertEqual('webdav:a');
      expect(resolved[3]).assertEqual('dlna:y');
    });

    it('keeps_cross_protocol_arrival_order_across_callbacks', 0, () => {
      let order: string[] = [];
      order = appendDiscoveryOrder(order, [webdavDiscoveryOrderKey('w1')]);
      order = appendDiscoveryOrder(order, [dlnaDiscoveryOrderKey('d1')]);
      order = appendDiscoveryOrder(order, [webdavDiscoveryOrderKey('w2')]);
      order = appendDiscoveryOrder(order, [webdavDiscoveryOrderKey('w1')]);
      const resolved: string[] = resolveDiscoveryOrder(order,
        [webdavDiscoveryOrderKey('w1'), webdavDiscoveryOrderKey('w2')],
        [dlnaDiscoveryOrderKey('d1')]);
      expect(resolved.length).assertEqual(3);
      expect(resolved[0]).assertEqual('webdav:w1');
      expect(resolved[1]).assertEqual('dlna:d1');
      expect(resolved[2]).assertEqual('webdav:w2');
    });
  });
}
