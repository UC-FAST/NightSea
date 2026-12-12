import { describe, expect, it } from '@ohos/hypium';
import {
  FlacMetadataResult, parseFlacMetadata
} from '../main/ets/service/audio/FlacMetadataParsing';
import { AudioTagInfo } from '../main/ets/service/audio/AudioTagModels';
import { decodeVorbisText, parseVorbisComments } from '../main/ets/service/audio/VorbisCommentParsing';

function asciiBytes(text: string): number[] {
  const result: number[] = [];
  for (let i = 0; i < text.length; i++) {
    result.push(text.charCodeAt(i));
  }
  return result;
}

function uint32Le(value: number): number[] {
  return [value & 0xFF, (value >>> 8) & 0xFF, (value >>> 16) & 0xFF, (value >>> 24) & 0xFF];
}

function uint32Be(value: number): number[] {
  return [(value >>> 24) & 0xFF, (value >>> 16) & 0xFF, (value >>> 8) & 0xFF, value & 0xFF];
}

function uint24Be(value: number): number[] {
  return [(value >>> 16) & 0xFF, (value >>> 8) & 0xFF, value & 0xFF];
}

function blockHeader(type: number, length: number, last: boolean): number[] {
  return [(last ? 0x80 : 0) | type, ...uint24Be(length)];
}

function streamInfoBody(sampleRate: number, totalSamples: number): number[] {
  const body: number[] = [];
  for (let i = 0; i < 34; i++) {
    body.push(0);
  }
  body[10] = (sampleRate >> 12) & 0xFF;
  body[11] = (sampleRate >> 4) & 0xFF;
  body[12] = (sampleRate & 0x0F) << 4;
  body[13] = Math.floor(totalSamples / 4294967296) & 0x0F;
  const low: number = totalSamples % 4294967296;
  body[14] = (low >>> 24) & 0xFF;
  body[15] = (low >>> 16) & 0xFF;
  body[16] = (low >>> 8) & 0xFF;
  body[17] = low & 0xFF;
  return body;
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
  const description: number[] = [];
  return [
    ...uint32Be(pictureType),
    ...uint32Be(mimeBytes.length), ...mimeBytes,
    ...uint32Be(description.length), ...description,
    ...uint32Be(1), ...uint32Be(1), ...uint32Be(24), ...uint32Be(0),
    ...uint32Be(data.length), ...data
  ];
}

function makeBlock(type: number, body: number[], last: boolean): number[] {
  return [...blockHeader(type, body.length, last), ...body];
}

function makeFlac(blocks: number[][]): Uint8Array {
  const bytes: number[] = [0x66, 0x4C, 0x61, 0x43];
  for (let i = 0; i < blocks.length; i++) {
    bytes.push(...blocks[i]);
  }
  return new Uint8Array(bytes);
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

export default function flacMetadataParsingTest() {
  describe('flac_metadata_parsing', () => {
    it('decodes_utf8_tag_text', 0, () => {
      const bytes: Uint8Array = new Uint8Array(asciiBytes('Neon'));
      expect(decodeVorbisText(bytes, 0, bytes.length)).assertEqual('Neon');
    });

    it('parses_vorbis_comment_body_directly', 0, () => {
      const body: Uint8Array = new Uint8Array(commentBody(['TITLE=Neon Nocturne']));
      const info: AudioTagInfo = new AudioTagInfo();
      const complete: boolean = parseVorbisComments(body, 0, body.length, info);
      expect(complete).assertTrue();
      expect(info.title).assertEqual('Neon Nocturne');
    });

    it('parses_streaminfo_comments_and_picture', 0, () => {
      const comments: string[] = [
        'TITLE=Neon Nocturne', 'ARTIST=webdav', 'ALBUM=Demo Album'
      ];
      const file: Uint8Array = makeFlac([
        makeBlock(0, streamInfoBody(44100, 441000), false),
        makeBlock(4, commentBody(comments), false),
        makeBlock(6, pictureBody(3, 'image/png', [1, 2, 3, 4]), true)
      ]);
      const result: FlacMetadataResult = parseFlacMetadata(file);
      expect(result.complete).assertTrue();
      const info = result.info;
      expect(info !== undefined).assertTrue();
      if (info === undefined) {
        return;
      }
      expect(info.title).assertEqual('Neon Nocturne');
      expect(info.artist).assertEqual('webdav');
      expect(info.album).assertEqual('Demo Album');
      expect(info.durationMs).assertEqual(10000);
      expect(info.cover !== undefined).assertTrue();
      if (info.cover !== undefined) {
        expect(info.cover.mimeType).assertEqual('image/png');
        expect(info.cover.data.length).assertEqual(4);
        expect(info.cover.data[0]).assertEqual(1);
      }
    });

    it('uses_album_artist_and_metadata_block_picture', 0, () => {
      const picture: number[] = pictureBody(3, 'image/jpeg', [9, 8, 7]);
      const encoded: string = base64Encode(picture);
      const comments: string[] = [
        'TITLE=Pastel', 'ALBUMARTIST=Various Artists', 'METADATA_BLOCK_PICTURE=' + encoded
      ];
      const file: Uint8Array = makeFlac([
        makeBlock(0, streamInfoBody(48000, 96000), false),
        makeBlock(4, commentBody(comments), true)
      ]);
      const result: FlacMetadataResult = parseFlacMetadata(file);
      expect(result.complete).assertTrue();
      const info = result.info;
      expect(info !== undefined).assertTrue();
      if (info === undefined) {
        return;
      }
      expect(info.artist).assertEqual('Various Artists');
      expect(info.durationMs).assertEqual(2000);
      expect(info.cover !== undefined).assertTrue();
      if (info.cover !== undefined) {
        expect(info.cover.mimeType).assertEqual('image/jpeg');
        expect(info.cover.data.length).assertEqual(3);
      }
    });

    it('reports_required_bytes_for_truncated_picture', 0, () => {
      const streamBlock: number[] = makeBlock(0, streamInfoBody(44100, 441000), false);
      const commentBlock: number[] = makeBlock(4,
        commentBody(['TITLE=Truncated']), false);
      const pictureBlock: number[] = makeBlock(6,
        pictureBody(3, 'image/png', [1, 2, 3, 4, 5, 6, 7, 8]), true);
      const full: Uint8Array = makeFlac([streamBlock, commentBlock, pictureBlock]);
      const truncateAt: number = 4 + streamBlock.length + commentBlock.length +
        Math.floor(pictureBlock.length / 2);
      const truncated: Uint8Array = full.slice(0, truncateAt);
      const result: FlacMetadataResult = parseFlacMetadata(truncated);
      expect(result.complete).assertFalse();
      expect(result.requiredBytes > truncated.length).assertTrue();
      expect(result.info !== undefined).assertTrue();
      if (result.info !== undefined) {
        expect(result.info.title).assertEqual('Truncated');
      }
    });

    it('returns_undefined_for_non_flac', 0, () => {
      const result: FlacMetadataResult = parseFlacMetadata(new Uint8Array([1, 2, 3, 4]));
      expect(result.complete).assertTrue();
      expect(result.info === undefined).assertTrue();
    });
  });
}
