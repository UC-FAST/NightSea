import { describe, expect, it } from '@ohos/hypium';
import {
  forEachCustomInfo, id3TagSize, isId3Tag, matchesAsciiKey, parseDecimalValue,
  parsePositiveIntInWindow, readUint32Le, syncSafe
} from '../main/ets/common/AudioTagBytes';

function bytesOf(text: string): Uint8Array {
  const buffer: ArrayBuffer = new ArrayBuffer(text.length);
  const bytes: Uint8Array = new Uint8Array(buffer);
  for (let i = 0; i < text.length; i++) {
    bytes[i] = text.charCodeAt(i);
  }
  return bytes;
}

function valuesOf(values: number[]): Uint8Array {
  const buffer: ArrayBuffer = new ArrayBuffer(values.length);
  const bytes: Uint8Array = new Uint8Array(buffer);
  for (let i = 0; i < values.length; i++) {
    bytes[i] = values[i];
  }
  return bytes;
}

function concatBytes(parts: Uint8Array[]): Uint8Array {
  let total: number = 0;
  for (let i = 0; i < parts.length; i++) {
    total += parts[i].length;
  }
  const buffer: ArrayBuffer = new ArrayBuffer(total);
  const bytes: Uint8Array = new Uint8Array(buffer);
  let offset: number = 0;
  for (let i = 0; i < parts.length; i++) {
    for (let j = 0; j < parts[i].length; j++) {
      bytes[offset] = parts[i][j];
      offset++;
    }
  }
  return bytes;
}

export default function audioTagBytesTest() {
  describe('audio_tag_bytes', () => {
    it('parses_id3_header_and_size', 0, () => {
      const bytes: Uint8Array = valuesOf([
        0x49, 0x44, 0x33, 0x03, 0x00, 0x00, 0x00, 0x00, 0x02, 0x01
      ]);
      expect(isId3Tag(bytes)).assertTrue();
      expect(syncSafe(bytes, 6)).assertEqual(257);
      expect(id3TagSize(bytes)).assertEqual(257);
      expect(isId3Tag(bytesOf('ID'))).assertFalse();
      expect(id3TagSize(bytesOf('TRCK'))).assertEqual(0);
    });

    it('matches_ascii_keys_case_insensitively', 0, () => {
      const bytes: Uint8Array = bytesOf('xxTrCkxx');
      expect(matchesAsciiKey(bytes, 2, 'TRCK')).assertTrue();
      expect(matchesAsciiKey(bytes, 2, 'trck')).assertTrue();
      expect(matchesAsciiKey(bytes, 3, 'TRCK')).assertFalse();
    });

    it('parses_positive_int_with_utf16_zeros', 0, () => {
      expect(parsePositiveIntInWindow(bytesOf('3/12'), 0)).assertEqual(3);
      expect(parsePositiveIntInWindow(bytesOf('12'), 0)).assertEqual(12);
      const utf16Le: Uint8Array = valuesOf([0x31, 0x00, 0x32, 0x00, 0x00, 0x00]);
      expect(parsePositiveIntInWindow(utf16Le, 0)).assertEqual(12);
      expect(parsePositiveIntInWindow(bytesOf('abc'), 0)).assertEqual(0);
    });

    it('parses_decimal_gain_values', 0, () => {
      expect(parseDecimalValue(bytesOf('-5.5 dB'), 0)).assertEqual(-5.5);
      expect(parseDecimalValue(bytesOf('+2'), 0)).assertEqual(2);
      expect(parseDecimalValue(bytesOf('3.25'), 0)).assertEqual(3.25);
      expect(parseDecimalValue(bytesOf('abc'), 0)).assertUndefined();
    });

    it('reads_little_endian_uint32', 0, () => {
      const bytes: Uint8Array = valuesOf([0x01, 0x02, 0x03, 0x04]);
      expect(readUint32Le(bytes, 0)).assertEqual(0x04030201);
      expect(readUint32Le(bytes, 2)).assertEqual(0);
    });

    it('iterates_custom_info_until_match', 0, () => {
      const info: Record<string, string> = { 'a': '1', 'trkn': '4/9', 'track': '7' };
      let visited: number = 0;
      let matched: string = '';
      forEachCustomInfo(info, (key: string, value: string): boolean => {
        visited++;
        if (key === 'trkn') {
          matched = value;
          return true;
        }
        return false;
      });
      expect(visited).assertEqual(2);
      expect(matched).assertEqual('4/9');
      let count: number = 0;
      forEachCustomInfo(undefined, (key: string, value: string): boolean => {
        count++;
        return false;
      });
      expect(count).assertEqual(0);
    });

    it('handles_truncated_buffers', 0, () => {
      const bytes: Uint8Array = concatBytes([bytesOf('ID3'), valuesOf([0x00])]);
      expect(isId3Tag(bytes)).assertFalse();
      expect(parsePositiveIntInWindow(bytes, 10)).assertEqual(0);
      expect(parseDecimalValue(bytes, 10)).assertUndefined();
    });
  });
}
