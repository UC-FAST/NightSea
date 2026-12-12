import { describe, expect, it } from '@ohos/hypium';
import { estimateMp3DurationMs, mp3FrameLength } from '../main/ets/service/audio/Mp3DurationParsing';

function setUint32Be(bytes: Uint8Array, index: number, value: number): void {
  bytes[index] = (value >>> 24) & 0xFF;
  bytes[index + 1] = (value >>> 16) & 0xFF;
  bytes[index + 2] = (value >>> 8) & 0xFF;
  bytes[index + 3] = value & 0xFF;
}

function mpeg1FrameHeader(): Uint8Array {
  const bytes: Uint8Array = new Uint8Array(128);
  bytes[0] = 0xFF;
  bytes[1] = 0xFB;
  bytes[2] = 0x90;
  bytes[3] = 0x00;
  return bytes;
}

export default function mp3DurationParsingTest() {
  describe('mp3_duration_parsing', () => {
    it('estimates_cbr_duration_from_first_frame', 0, () => {
      const bytes: Uint8Array = mpeg1FrameHeader();
      const duration: number = estimateMp3DurationMs(bytes, 41700, 0);
      expect(duration > 2500).assertTrue();
      expect(duration < 2700).assertTrue();
    });

    it('uses_xing_frame_count_when_present', 0, () => {
      const bytes: Uint8Array = mpeg1FrameHeader();
      const xingOffset: number = 36;
      bytes[xingOffset] = 0x58;
      bytes[xingOffset + 1] = 0x69;
      bytes[xingOffset + 2] = 0x6E;
      bytes[xingOffset + 3] = 0x67;
      setUint32Be(bytes, xingOffset + 4, 1);
      setUint32Be(bytes, xingOffset + 8, 100);
      const duration: number = estimateMp3DurationMs(bytes, 100000, 0);
      expect(duration).assertEqual(2612);
    });

    it('computes_mpeg1_layer3_frame_length', 0, () => {
      expect(mp3FrameLength(3, 9, 0, false)).assertEqual(417);
    });

    it('returns_zero_for_invalid_bytes', 0, () => {
      expect(estimateMp3DurationMs(new Uint8Array([0, 0, 0, 0]), 1000, 0)).assertEqual(0);
    });
  });
}
