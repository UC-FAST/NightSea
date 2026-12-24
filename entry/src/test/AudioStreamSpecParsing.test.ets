import { describe, expect, it } from '@ohos/hypium';
import {
  AudioStreamSpec, parseAudioStreamSpec, parseMp4MoovSpec
} from '../main/ets/service/audio/AudioStreamSpecParsing';

function asciiBytes(text: string): number[] {
  const result: number[] = [];
  for (let i = 0; i < text.length; i++) {
    result.push(text.charCodeAt(i));
  }
  return result;
}

function zeros(count: number): number[] {
  const result: number[] = [];
  for (let i = 0; i < count; i++) {
    result.push(0);
  }
  return result;
}

function uint16Le(value: number): number[] {
  return [value & 0xFF, (value >>> 8) & 0xFF];
}

function uint16Be(value: number): number[] {
  return [(value >>> 8) & 0xFF, value & 0xFF];
}

function uint32Le(value: number): number[] {
  return [value & 0xFF, (value >>> 8) & 0xFF, (value >>> 16) & 0xFF, (value >>> 24) & 0xFF];
}

function uint32Be(value: number): number[] {
  return [(value >>> 24) & 0xFF, (value >>> 16) & 0xFF, (value >>> 8) & 0xFF, value & 0xFF];
}

function concat(parts: number[][]): number[] {
  const result: number[] = [];
  for (let i = 0; i < parts.length; i++) {
    const part: number[] = parts[i];
    for (let j = 0; j < part.length; j++) {
      result.push(part[j]);
    }
  }
  return result;
}

function flacFile(sampleRate: number, channels: number, bitDepth: number): Uint8Array {
  const body: number[] = zeros(34);
  body[10] = (sampleRate >> 12) & 0xFF;
  body[11] = (sampleRate >> 4) & 0xFF;
  body[12] = ((sampleRate & 0x0F) << 4) | (((channels - 1) & 0x07) << 1) |
    (((bitDepth - 1) >> 4) & 0x01);
  body[13] = ((bitDepth - 1) & 0x0F) << 4;
  return new Uint8Array([
    0x66, 0x4C, 0x61, 0x43, 0x80, 0x00, 0x00, 0x22, ...body
  ]);
}

function riffChunk(id: string, data: number[]): number[] {
  const bytes: number[] = [...asciiBytes(id), ...uint32Le(data.length), ...data];
  if ((data.length & 1) !== 0) {
    bytes.push(0);
  }
  return bytes;
}

function wavFmtChunk(formatTag: number, channels: number, sampleRate: number,
  bits: number, validBits: number): number[] {
  const blockAlign: number = channels * (bits / 8);
  const data: number[] = [
    ...uint16Le(formatTag), ...uint16Le(channels), ...uint32Le(sampleRate),
    ...uint32Le(sampleRate * blockAlign), ...uint16Le(blockAlign), ...uint16Le(bits)
  ];
  if (formatTag === 0xFFFE) {
    data.push(...uint16Le(22), ...uint16Le(validBits), ...uint32Le(0), ...zeros(16));
  }
  return riffChunk('fmt ', data);
}

function wavFile(chunks: number[][]): Uint8Array {
  const body: number[] = concat(chunks);
  return new Uint8Array([
    ...asciiBytes('RIFF'), ...uint32Le(body.length + 4), ...asciiBytes('WAVE'), ...body
  ]);
}

function syncSafeBytes(value: number): number[] {
  return [(value >> 21) & 0x7F, (value >> 14) & 0x7F, (value >> 7) & 0x7F, value & 0x7F];
}

function mp3FileWithTagBody(tagBody: number[], frameHeader: number[]): Uint8Array {
  return new Uint8Array([
    0x49, 0x44, 0x33, 0x04, 0x00, 0x00, ...syncSafeBytes(tagBody.length),
    ...tagBody, ...frameHeader
  ]);
}

function mp3File(frameHeader: number[]): Uint8Array {
  return mp3FileWithTagBody(zeros(10), frameHeader);
}

function adtsFile(rateIndex: number, channelConfig: number): Uint8Array {
  const b2: number = (1 << 6) | (rateIndex << 2) | ((channelConfig >> 2) & 0x01);
  const b3: number = ((channelConfig & 0x03) << 6) | 0x20;
  return new Uint8Array([0xFF, 0xF1, b2, b3, 0x50, 0x80, 0x00]);
}

function oggPage(headerType: number, serial: number, sequence: number,
  packet: number[]): number[] {
  const lacing: number[] = [];
  let remaining: number = packet.length;
  while (remaining >= 255) {
    lacing.push(255);
    remaining -= 255;
  }
  lacing.push(remaining);
  return [
    0x4F, 0x67, 0x67, 0x53, 0, headerType,
    0, 0, 0, 0, 0, 0, 0, 0,
    ...uint32Le(serial), ...uint32Le(sequence), ...uint32Le(0),
    lacing.length, ...lacing, ...packet
  ];
}

function vorbisIdentification(channels: number): number[] {
  return [
    1, ...asciiBytes('vorbis'), ...uint32Le(0), channels, ...uint32Le(44100),
    ...uint32Le(0), ...uint32Le(0), ...uint32Le(0), 0, 1
  ];
}

function vorbisComment(): number[] {
  const vendor: number[] = asciiBytes('nightsea-test');
  return [3, ...asciiBytes('vorbis'), ...uint32Le(vendor.length), ...vendor, ...uint32Le(0)];
}

function opusHead(channels: number): number[] {
  return [
    ...asciiBytes('OpusHead'), 1, channels, ...uint16Le(312), ...uint32Le(48000), ...uint16Le(0), 0
  ];
}

function opusTags(): number[] {
  const vendor: number[] = asciiBytes('nightsea-test');
  return [...asciiBytes('OpusTags'), ...uint32Le(vendor.length), ...vendor, ...uint32Le(0)];
}

function mp4Box(type: string, payload: number[]): number[] {
  return [...uint32Be(payload.length + 8), ...asciiBytes(type), ...payload];
}

function mp4Hdlr(handler: string): number[] {
  return mp4Box('hdlr', [...uint32Be(0), ...uint32Be(0), ...asciiBytes(handler), ...zeros(13)]);
}

function mp4Mdhd(timescale: number): number[] {
  return mp4Box('mdhd', [
    ...uint32Be(0), ...uint32Be(0), ...uint32Be(0), ...uint32Be(timescale),
    ...uint32Be(0), ...uint16Le(0)
  ]);
}

function mp4Stsd(entries: number[][]): number[] {
  return mp4Box('stsd', [...uint32Be(0), ...uint32Be(entries.length), ...concat(entries)]);
}

function mp4AudioEntry(format: string, channels: number, sampleSize: number,
  entryRate: number, children: number[][]): number[] {
  const payload: number[] = [
    ...zeros(6), ...uint16Be(1),
    ...uint16Be(0), ...uint16Be(0), ...uint32Be(0),
    ...uint16Be(channels), ...uint16Be(sampleSize), ...uint16Be(0), ...uint16Be(0),
    ...uint16Be(entryRate), ...uint16Le(0),
    ...concat(children)
  ];
  return mp4Box(format, payload);
}

function mp4AlacConfig(bitDepth: number, channels: number, sampleRate: number): number[] {
  const config: number[] = [
    ...uint32Be(4096), 0, bitDepth, 40, 10, 14, channels,
    ...uint16Be(255), ...uint32Be(0), ...uint32Be(0), ...uint32Be(sampleRate)
  ];
  return mp4Box('alac', [...uint32Be(0), ...config]);
}

function mp4Trak(handler: string, timescale: number, stsd: number[]): number[] {
  const minf: number[] = mp4Box('minf', mp4Box('stbl', stsd));
  const mdia: number[] = mp4Box('mdia',
    concat([mp4Hdlr(handler), mp4Mdhd(timescale), minf]));
  return mp4Box('trak', mdia);
}

function mp4Moov(traks: number[][]): Uint8Array {
  return new Uint8Array(mp4Box('moov', concat(traks)));
}

export default function audioStreamSpecParsingTest() {
  describe('audio_stream_spec_parsing', () => {
    it('parses_flac_streaminfo_spec', 0, () => {
      const hires: AudioStreamSpec = parseAudioStreamSpec(flacFile(96000, 2, 24));
      expect(hires.sampleRate).assertEqual(96000);
      expect(hires.channels).assertEqual(2);
      expect(hires.bitDepth).assertEqual(24);

      const stereo: AudioStreamSpec = parseAudioStreamSpec(flacFile(44100, 1, 16));
      expect(stereo.sampleRate).assertEqual(44100);
      expect(stereo.channels).assertEqual(1);
      expect(stereo.bitDepth).assertEqual(16);
    });

    it('parses_wav_fmt_chunk_and_extensible_valid_bits', 0, () => {
      const pcm: Uint8Array = wavFile([
        riffChunk('JUNK', [1, 2, 3, 4]),
        wavFmtChunk(1, 2, 48000, 16, 0),
        riffChunk('data', [0, 0])
      ]);
      const pcmSpec: AudioStreamSpec = parseAudioStreamSpec(pcm);
      expect(pcmSpec.sampleRate).assertEqual(48000);
      expect(pcmSpec.channels).assertEqual(2);
      expect(pcmSpec.bitDepth).assertEqual(16);

      const extensible: Uint8Array = wavFile([
        wavFmtChunk(0xFFFE, 6, 96000, 32, 24),
        riffChunk('data', [0, 0])
      ]);
      const extSpec: AudioStreamSpec = parseAudioStreamSpec(extensible);
      expect(extSpec.sampleRate).assertEqual(96000);
      expect(extSpec.channels).assertEqual(6);
      expect(extSpec.bitDepth).assertEqual(24);
    });

    it('parses_mp3_frame_header_channels_after_id3', 0, () => {
      const stereo: AudioStreamSpec = parseAudioStreamSpec(mp3File([0xFF, 0xFB, 0x90, 0x40]));
      expect(stereo.sampleRate).assertEqual(44100);
      expect(stereo.channels).assertEqual(2);
      expect(stereo.bitDepth).assertEqual(0);

      const mono: AudioStreamSpec = parseAudioStreamSpec(mp3File([0xFF, 0xFB, 0x90, 0xC0]));
      expect(mono.sampleRate).assertEqual(44100);
      expect(mono.channels).assertEqual(1);
      expect(mono.bitDepth).assertEqual(0);

      const falseAdtsTag: number[] = [0xFF, 0xF1, 0x50, 0xA0, 0, 0, 0, 0];
      const tagged: AudioStreamSpec = parseAudioStreamSpec(
        mp3FileWithTagBody(falseAdtsTag, [0xFF, 0xFB, 0x90, 0x40]));
      expect(tagged.sampleRate).assertEqual(44100);
      expect(tagged.channels).assertEqual(2);
      expect(tagged.bitDepth).assertEqual(0);
    });

    it('parses_adts_aac_channels_without_mp3_fallback', 0, () => {
      const stereo: AudioStreamSpec = parseAudioStreamSpec(adtsFile(4, 2));
      expect(stereo.sampleRate).assertEqual(44100);
      expect(stereo.channels).assertEqual(2);
      expect(stereo.bitDepth).assertEqual(0);

      const mono: AudioStreamSpec = parseAudioStreamSpec(adtsFile(3, 1));
      expect(mono.sampleRate).assertEqual(48000);
      expect(mono.channels).assertEqual(1);
    });

    it('parses_ogg_vorbis_and_opus_channels', 0, () => {
      const vorbis: Uint8Array = new Uint8Array([
        ...oggPage(0x02, 7, 0, vorbisIdentification(1)),
        ...oggPage(0, 7, 1, vorbisComment())
      ]);
      const vorbisSpec: AudioStreamSpec = parseAudioStreamSpec(vorbis);
      expect(vorbisSpec.sampleRate).assertEqual(44100);
      expect(vorbisSpec.channels).assertEqual(1);
      expect(vorbisSpec.bitDepth).assertEqual(0);

      const opus: Uint8Array = new Uint8Array([
        ...oggPage(0x02, 9, 0, opusHead(2)),
        ...oggPage(0, 9, 1, opusTags())
      ]);
      const opusSpec: AudioStreamSpec = parseAudioStreamSpec(opus);
      expect(opusSpec.sampleRate).assertEqual(48000);
      expect(opusSpec.channels).assertEqual(2);
      expect(opusSpec.bitDepth).assertEqual(0);
    });

    it('parses_mp4_alac_and_aac_audio_tracks', 0, () => {
      const alacStsd: number[] = mp4Stsd([
        mp4AudioEntry('alac', 2, 24, 44100, [mp4AlacConfig(24, 2, 96000)])
      ]);
      const alac: AudioStreamSpec = parseMp4MoovSpec(mp4Moov([
        mp4Trak('vide', 30000, mp4Stsd([mp4AudioEntry('avc1', 0, 0, 0, [])])),
        mp4Trak('soun', 44100, alacStsd)
      ]));
      expect(alac.sampleRate).assertEqual(96000);
      expect(alac.channels).assertEqual(2);
      expect(alac.bitDepth).assertEqual(24);

      const aacStsd: number[] = mp4Stsd([
        mp4AudioEntry('mp4a', 2, 16, 0, [])
      ]);
      const aac: AudioStreamSpec = parseMp4MoovSpec(mp4Moov([
        mp4Trak('soun', 44100, aacStsd)
      ]));
      expect(aac.sampleRate).assertEqual(44100);
      expect(aac.channels).assertEqual(2);
      expect(aac.bitDepth).assertEqual(0);
    });

    it('returns_zero_spec_for_invalid_or_truncated_input', 0, () => {
      const random: AudioStreamSpec = parseAudioStreamSpec(new Uint8Array([1, 2, 3, 4, 5]));
      expect(random.sampleRate).assertEqual(0);
      expect(random.channels).assertEqual(0);
      expect(random.bitDepth).assertEqual(0);

      const truncatedFlac: AudioStreamSpec =
        parseAudioStreamSpec(flacFile(96000, 2, 24).slice(0, 20));
      expect(truncatedFlac.sampleRate).assertEqual(0);

      const badBox: AudioStreamSpec =
        parseMp4MoovSpec(new Uint8Array([...uint32Be(4), ...asciiBytes('moov')]));
      expect(badBox.sampleRate).assertEqual(0);

      const badStsdSize: AudioStreamSpec = parseMp4MoovSpec(mp4Moov([
        mp4Box('trak', mp4Box('mdia', concat([
          mp4Hdlr('soun'),
          mp4Mdhd(44100),
          mp4Box('minf', mp4Box('stbl', mp4Box('stsd', [
            ...uint32Be(0), ...uint32Be(1), ...uint32Be(12), ...asciiBytes('mp4a'), ...zeros(4)
          ])))
        ])))
      ]));
      expect(badStsdSize.sampleRate).assertEqual(0);
    });
  });
}
