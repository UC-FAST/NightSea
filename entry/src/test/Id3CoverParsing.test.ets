import { describe, expect, it } from '@ohos/hypium';
import {
  Id3CoverData, Id3TagInfo, parseId3Cover, parseId3Tag
} from '../main/ets/service/audio/Id3CoverParsing';

function asciiBytes(text: string): number[] {
  const result: number[] = [];
  for (let i = 0; i < text.length; i++) {
    result.push(text.charCodeAt(i));
  }
  return result;
}

function syncSafeBytes(value: number): number[] {
  return [
    (value >>> 21) & 0x7F,
    (value >>> 14) & 0x7F,
    (value >>> 7) & 0x7F,
    value & 0x7F
  ];
}

function uint32BeBytes(value: number): number[] {
  return [
    (value >>> 24) & 0xFF,
    (value >>> 16) & 0xFF,
    (value >>> 8) & 0xFF,
    value & 0xFF
  ];
}

function frameV23(id: string, body: number[]): number[] {
  return [...asciiBytes(id), ...uint32BeBytes(body.length), 0, 0, ...body];
}

function makeTag(frames: number[][]): Uint8Array {
  const body: number[] = [];
  for (let i = 0; i < frames.length; i++) {
    body.push(...frames[i]);
  }
  return new Uint8Array([
    ...asciiBytes('ID3'), 3, 0, 0, ...syncSafeBytes(body.length), ...body
  ]);
}

function textBody(text: string): number[] {
  return [0, ...asciiBytes(text)];
}

function apicBody(): number[] {
  return [0, ...asciiBytes('image/png'), 0, 3, 0, 1, 2, 3, 4];
}

export default function id3CoverParsingTest() {
  describe('id3_cover_parsing', () => {
    it('parses_text_tags_and_front_cover', 0, () => {
      const bytes: Uint8Array = makeTag([
        frameV23('TIT2', textBody('Neon Nocturne')),
        frameV23('TPE1', textBody('webdav')),
        frameV23('TALB', textBody('Demo Album')),
        frameV23('TLEN', textBody('9500')),
        frameV23('APIC', apicBody())
      ]);
      const info: Id3TagInfo | undefined = parseId3Tag(bytes);
      expect(info !== undefined).assertTrue();
      if (info === undefined) {
        return;
      }
      expect(info.title).assertEqual('Neon Nocturne');
      expect(info.artist).assertEqual('webdav');
      expect(info.album).assertEqual('Demo Album');
      expect(info.durationMs).assertEqual(9500);
      expect(info.cover !== undefined).assertTrue();
      if (info.cover !== undefined) {
        expect(info.cover.mimeType).assertEqual('image/png');
        expect(info.cover.data.length).assertEqual(4);
        expect(info.cover.data[0]).assertEqual(1);
      }
    });

    it('returns_undefined_when_not_id3', 0, () => {
      const bytes: Uint8Array = new Uint8Array([1, 2, 3, 4]);
      expect(parseId3Tag(bytes) === undefined).assertTrue();
      expect(parseId3Cover(bytes) === undefined).assertTrue();
    });

    it('keeps_cover_wrapper_compatible', 0, () => {
      const bytes: Uint8Array = makeTag([frameV23('APIC', apicBody())]);
      const cover: Id3CoverData | undefined = parseId3Cover(bytes);
      expect(cover !== undefined).assertTrue();
      if (cover !== undefined) {
        expect(cover.data.length).assertEqual(4);
      }
    });
  });
}
