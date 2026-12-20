import { describe, expect, it } from '@ohos/hypium';
import { fnv1aBytes, fnv1aString } from '../main/ets/common/HashUtil';
import { formCardHash } from '../main/ets/common/FormCardHash';

export default function hashUtilTest() {
  describe('hash_util', () => {
    it('computes_fnv1a_string_vectors', 0, () => {
      expect(fnv1aString('')).assertEqual('811c9dc5_0');
      expect(fnv1aString('a')).assertEqual('e40c292c_1');
      expect(fnv1aString('abc')).assertEqual('1a47e90b_3');
    });

    it('computes_fnv1a_bytes_vectors', 0, () => {
      expect(fnv1aBytes(new Uint8Array([0x61]))).assertEqual('e40c292c_1');
      expect(fnv1aBytes(new Uint8Array([0x61, 0x62, 0x63]))).assertEqual('1a47e90b_3');
      expect(fnv1aBytes(new Uint8Array([]))).assertEqual('811c9dc5_0');
    });

    it('keeps_form_card_hash_compatible', 0, () => {
      expect(formCardHash('')).assertEqual(0);
      expect(formCardHash('a')).assertEqual(97);
      expect(formCardHash('ab')).assertEqual((97 * 31 + 98) % 1000000007);
    });
  });
}
