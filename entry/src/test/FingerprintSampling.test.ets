import { describe, expect, it } from '@ohos/hypium';
import {
  encodeFingerprintResult,
  fingerprintFromBlocks,
  fingerprintKey,
  FINGERPRINT_BLOCK,
  sampleOffsets
} from '../main/ets/common/FingerprintSampling';

export default function fingerprintSamplingTest() {
  describe('FingerprintSampling', () => {
    it('samples_tiny_file_at_zero', 0, () => {
      const offsets: number[] = sampleOffsets(1, FINGERPRINT_BLOCK);
      expect(offsets.length).assertEqual(1);
      expect(offsets[0]).assertEqual(0);
    });

    it('dedupes_small_file_offsets', 0, () => {
      const offsets: number[] = sampleOffsets(100, FINGERPRINT_BLOCK);
      expect(offsets.length).assertEqual(4);
      expect(offsets[0]).assertEqual(0);
      expect(offsets[1]).assertEqual(25);
      expect(offsets[2]).assertEqual(50);
      expect(offsets[3]).assertEqual(75);
    });

    it('sorts_large_file_offsets', 0, () => {
      const offsets: number[] = sampleOffsets(200000, FINGERPRINT_BLOCK);
      expect(offsets.length).assertEqual(5);
      expect(offsets[0]).assertEqual(0);
      expect(offsets[1]).assertEqual(50000);
      expect(offsets[2]).assertEqual(100000);
      expect(offsets[3]).assertEqual(134464);
      expect(offsets[4]).assertEqual(150000);
    });

    it('keeps_fingerprint_format', 0, () => {
      expect(fingerprintKey(123, 'abc')).assertEqual('v1:123:abc');
    });

    it('encodes_taskpool_result', 0, () => {
      expect(encodeFingerprintResult(123, 'v1:123:abc')).assertEqual('123|v1:123:abc');
    });

    it('hashes_sampled_blocks_deterministically', 0, () => {
      expect(fingerprintFromBlocks(3, [])).assertEqual('');
      const first: string = fingerprintFromBlocks(6,
        [new Uint8Array([1, 2, 3]).buffer, new Uint8Array([4, 5, 6]).buffer]);
      const second: string = fingerprintFromBlocks(6,
        [new Uint8Array([1, 2, 3]).buffer, new Uint8Array([4, 5, 6]).buffer]);
      expect(first).assertEqual(second);
      expect(first.startsWith('v1:6:')).assertEqual(true);
    });
  });
}
