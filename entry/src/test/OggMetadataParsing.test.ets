import { describe, expect, it } from '@ohos/hypium';
import {
  estimateOggDurationMs, OggMetadataResult, parseOggMetadata
} from '../main/ets/service/audio/OggMetadataParsing';

function asciiBytes(text: string): number[] {
  const result: number[] = [];
  for (let i = 0; i < text.length; i++) {
    result.push(text.charCodeAt(i));
  }
  return result;
}

function uint16Le(value: number): number[] {
  return [value & 0xFF, (value >>> 8) & 0xFF];
}

function uint32Le(value: number): number[] {
  return [value & 0xFF, (value >>> 8) & 0xFF, (value >>> 16) & 0xFF, (value >>> 24) & 0xFF];
}

function uint32Be(value: number): number[] {
  return [(value >>> 24) & 0xFF, (value >>> 16) & 0xFF, (value >>> 8) & 0xFF, value & 0xFF];
}

function granuleLe(value: number): number[] {
  return [...uint32Le(value % 4294967296), ...uint32Le(Math.floor(value / 4294967296))];
}

function oggPage(headerType: number, granule: number, serial: number, sequence: number,
  packets: number[][]): number[] {
  const lacing: number[] = [];
  const payload: number[] = [];
  for (let p = 0; p < packets.length; p++) {
    const packet: number[] = packets[p];
    let remaining: number = packet.length;
    while (remaining >= 255) {
      lacing.push(255);
      remaining -= 255;
    }
    lacing.push(remaining);
    payload.push(...packet);
  }
  return [
    0x4F, 0x67, 0x67, 0x53, 0, headerType,
    ...granuleLe(granule), ...uint32Le(serial), ...uint32Le(sequence), ...uint32Le(0),
    lacing.length, ...lacing, ...payload
  ];
}

function commentBody(comments: string[]): number[] {
  const vendor: number[] = asciiBytes('nightsea-test');
  const body: number[] = [...uint32Le(vendor.length), ...vendor, ...uint32Le(comments.length)];
  for (let i = 0; i < comments.length; i++) {
    const entry: number[] = asciiBytes(comments[i]);
    body.push(...uint32Le(entry.length), ...entry);
  }
  return body;
}

function pictureBody(pictureType: number, mime: string, data: number[]): number[] {
  const mimeBytes: number[] = asciiBytes(mime);
  return [
    ...uint32Be(pictureType),
    ...uint32Be(mimeBytes.length), ...mimeBytes,
    ...uint32Be(0),
    ...uint32Be(1), ...uint32Be(1), ...uint32Be(24), ...uint32Be(0),
    ...uint32Be(data.length), ...data
  ];
}

function vorbisIdentification(): number[] {
  return [
    1, ...asciiBytes('vorbis'), ...uint32Le(0), 1, ...uint32Le(44100),
    ...uint32Le(0), ...uint32Le(0), ...uint32Le(0), 0, 1
  ];
}

function vorbisComment(comments: string[]): number[] {
  return [3, ...asciiBytes('vorbis'), ...commentBody(comments)];
}

function opusHead(): number[] {
  return [
    ...asciiBytes('OpusHead'), 1, 2, ...uint16Le(312), ...uint32Le(48000),
    ...uint16Le(0), 0
  ];
}

function opusTags(comments: string[]): number[] {
  return [...asciiBytes('OpusTags'), ...commentBody(comments)];
}

function base64Encode(bytes: number[]): string {
  const alphabet: string =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  let result: string = '';
  for (let i = 0; i < bytes.length; i += 3) {
    const first: number = bytes[i];
    const hasSecond: boolean = i + 1 < bytes.length;
    const hasThird: boolean = i + 2 < bytes.length;
    const second: number = hasSecond ? bytes[i + 1] : 0;
    const third: number = hasThird ? bytes[i + 2] : 0;
    result += alphabet[first >> 2];
    result += alphabet[((first & 0x03) << 4) | (second >> 4)];
    result += hasSecond ? alphabet[((second & 0x0F) << 2) | (third >> 6)] : '=';
    result += hasThird ? alphabet[third & 0x3F] : '=';
  }
  return result;
}

export default function oggMetadataParsingTest() {
  describe('ogg_metadata_parsing', () => {
    it('parses_vorbis_comments_and_picture', 0, () => {
      const picture: number[] = pictureBody(3, 'image/png', [1, 2, 3, 4]);
      const encoded: string = base64Encode(picture);
      const comments: string[] = [
        'TITLE=Neon Nocturne', 'ARTIST=webdav', 'ALBUM=Demo Album',
        'METADATA_BLOCK_PICTURE=' + encoded
      ];
      const serial: number = 7;
      const bytes: Uint8Array = new Uint8Array([
        ...oggPage(0x02, 0, serial, 0, [vorbisIdentification()]),
        ...oggPage(0, 0, serial, 1, [vorbisComment(comments)])
      ]);
      const result: OggMetadataResult = parseOggMetadata(bytes);
      expect(result.complete).assertTrue();
      const info = result.info;
      expect(info !== undefined).assertTrue();
      if (info === undefined) {
        return;
      }
      expect(info.title).assertEqual('Neon Nocturne');
      expect(info.artist).assertEqual('webdav');
      expect(info.album).assertEqual('Demo Album');
      expect(info.sampleRate).assertEqual(44100);
      expect(info.channels).assertEqual(1);
      expect(info.isOpus).assertFalse();
      expect(info.serial).assertEqual(serial);
      expect(info.cover !== undefined).assertTrue();
      if (info.cover !== undefined) {
        expect(info.cover.data.length).assertEqual(4);
      }
    });

    it('parses_opus_tags_and_preskip', 0, () => {
      const comments: string[] = ['TITLE=Opus Track', 'ARTIST=Test Artist'];
      const serial: number = 9;
      const bytes: Uint8Array = new Uint8Array([
        ...oggPage(0x02, 0, serial, 0, [opusHead()]),
        ...oggPage(0, 0, serial, 1, [opusTags(comments)])
      ]);
      const result: OggMetadataResult = parseOggMetadata(bytes);
      expect(result.complete).assertTrue();
      const info = result.info;
      expect(info !== undefined).assertTrue();
      if (info === undefined) {
        return;
      }
      expect(info.title).assertEqual('Opus Track');
      expect(info.artist).assertEqual('Test Artist');
      expect(info.isOpus).assertTrue();
      expect(info.sampleRate).assertEqual(48000);
      expect(info.channels).assertEqual(2);
      expect(info.preSkip).assertEqual(312);
    });

    it('estimates_vorbis_and_opus_duration_from_last_granule', 0, () => {
      const vorbisTail: Uint8Array =
        new Uint8Array(oggPage(0x04, 441000, 7, 5, []));
      expect(estimateOggDurationMs(vorbisTail, 44100, 0, false, 7)).assertEqual(10000);

      const opusTail: Uint8Array =
        new Uint8Array(oggPage(0x04, 480000, 9, 5, []));
      const opusDuration: number = estimateOggDurationMs(opusTail, 48000, 312, true, 9);
      expect(opusDuration > 9900).assertTrue();
      expect(opusDuration < 10000).assertTrue();
    });

    it('reports_required_bytes_for_truncated_page', 0, () => {
      const serial: number = 11;
      const page: number[] = oggPage(0, 0, serial, 1, [vorbisComment(['TITLE=Truncated'])]);
      const bytes: number[] = [
        ...oggPage(0x02, 0, serial, 0, [vorbisIdentification()]),
        ...page
      ];
      const truncated: Uint8Array = new Uint8Array(bytes.slice(0, bytes.length - 3));
      const result: OggMetadataResult = parseOggMetadata(truncated);
      expect(result.complete).assertFalse();
      expect(result.requiredBytes > truncated.length).assertTrue();
    });

    it('returns_undefined_for_non_ogg', 0, () => {
      const result: OggMetadataResult = parseOggMetadata(new Uint8Array([1, 2, 3, 4]));
      expect(result.complete).assertTrue();
      expect(result.info === undefined).assertTrue();
    });
  });
}
