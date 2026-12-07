import { describe, expect, it } from '@ohos/hypium';
import {
  parseTrackNumberFromBytes, parseTrackNumberFromCustomInfo, parseTrackNumberFromMp4, parseTrackText
} from '../main/ets/service/audio/TrackTagParsing';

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

function id3Header(version: number): Uint8Array {
  return valuesOf([0x49, 0x44, 0x33, version, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]);
}

export default function trackTagParsingTest() {
  describe('track_tag_parsing', () => {
    it('parses_track_text', 0, () => {
      expect(parseTrackText('3/12')).assertEqual(3);
      expect(parseTrackText('03')).assertEqual(3);
      expect(parseTrackText(' 12 ')).assertEqual(12);
      expect(parseTrackText('abc')).assertEqual(0);
      expect(parseTrackText('')).assertEqual(0);
    });

    it('parses_id3v23_track_frame', 0, () => {
      const bytes: Uint8Array = concatBytes([
        id3Header(3),
        bytesOf('TRCK'),
        valuesOf([0x00, 0x00, 0x00, 0x07]),
        valuesOf([0x00, 0x00, 0x00]),
        bytesOf('3/12')
      ]);
      expect(parseTrackNumberFromBytes(bytes)).assertEqual(3);
    });

    it('parses_id3v22_track_frame', 0, () => {
      const bytes: Uint8Array = concatBytes([
        id3Header(2),
        bytesOf('TRK'),
        valuesOf([0x00, 0x00, 0x02]),
        valuesOf([0x00]),
        bytesOf('7')
      ]);
      expect(parseTrackNumberFromBytes(bytes)).assertEqual(7);
    });

    it('parses_vorbis_tracknumber', 0, () => {
      const bytes: Uint8Array = bytesOf('ARTIST=Night\0TRACKNUMBER=9\0');
      expect(parseTrackNumberFromBytes(bytes)).assertEqual(9);
    });

    it('ignores_tracktotal_and_reads_tracknumber', 0, () => {
      const bytes: Uint8Array = bytesOf('TRACKTOTAL=12\0TRACKNUMBER=4\0');
      expect(parseTrackNumberFromBytes(bytes)).assertEqual(4);
    });

    it('parses_ape_track', 0, () => {
      const bytes: Uint8Array = concatBytes([
        bytesOf('Track'),
        valuesOf([0x00]),
        bytesOf('5')
      ]);
      expect(parseTrackNumberFromBytes(bytes)).assertEqual(5);
    });

    it('parses_mp4_trkn', 0, () => {
      const bytes: Uint8Array = valuesOf([
        0x74, 0x72, 0x6B, 0x6E,
        0x00, 0x00, 0x00, 0x18,
        0x64, 0x61, 0x74, 0x61,
        0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00,
        0x00, 0x00,
        0x00, 0x04,
        0x00, 0x0C
      ]);
      expect(parseTrackNumberFromMp4(bytes)).assertEqual(4);
      expect(parseTrackNumberFromBytes(bytes)).assertEqual(4);
    });

    it('parses_custom_info_and_excludes_replaygain', 0, () => {
      const trackInfo: Record<string, string> = { 'trkn': '4/9' };
      expect(parseTrackNumberFromCustomInfo(trackInfo)).assertEqual(4);
      const gainInfo: Record<string, string> = { 'REPLAYGAIN_TRACK_GAIN': '-5.0 dB' };
      expect(parseTrackNumberFromCustomInfo(gainInfo)).assertEqual(0);
      expect(parseTrackNumberFromCustomInfo(undefined)).assertEqual(0);
    });

    it('returns_zero_for_truncated_or_malformed_bytes', 0, () => {
      expect(parseTrackNumberFromBytes(valuesOf([]))).assertEqual(0);
      expect(parseTrackNumberFromBytes(valuesOf([0x49, 0x44, 0x33, 0x03, 0x00, 0x00])))
        .assertEqual(0);
      expect(parseTrackNumberFromBytes(bytesOf('TRCK'))).assertEqual(0);
      const truncatedMp4: Uint8Array = valuesOf([0x74, 0x72, 0x6B, 0x6E, 0x00, 0x00]);
      expect(parseTrackNumberFromMp4(truncatedMp4)).assertEqual(0);
    });
  });
}
