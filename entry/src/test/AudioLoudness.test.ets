import { describe, expect, it } from '@ohos/hypium';
import { LOUDNESS_TARGET_STANDARD } from '../main/ets/model/LoudnessTarget';
import {
  appliedGain, canonicalGainFromLufs, isCalibratedSource, LOUDNESS_CANONICAL_TARGET_LUFS,
  loudnessSourceKind, LoudnessSourceKind, peakLimitedGain, tagGainForTarget
} from '../main/ets/service/audio/AudioLoudnessMath';
import {
  decodeLoudnessTagInfo, encodeLoudnessTagInfo, LoudnessTagInfo, parseLoudnessGainText,
  parseLoudnessPeakText, readCustomLoudnessTag, scanLoudnessTagBytes
} from '../main/ets/common/LoudnessTagScan';

function asciiBytes(text: string): Uint8Array {
  const bytes: Uint8Array = new Uint8Array(text.length);
  for (let i = 0; i < text.length; i++) {
    bytes[i] = text.charCodeAt(i);
  }
  return bytes;
}

export default function audioLoudnessTest() {
  describe('audio_loudness', () => {
    it('uses_standard_loudness_target', 0, () => {
      expect(LOUDNESS_TARGET_STANDARD).assertEqual(-14);
      expect(LOUDNESS_CANONICAL_TARGET_LUFS).assertEqual(-14);
    });

    it('classifies_source_kinds', 0, () => {
      expect(loudnessSourceKind('REPLAYGAIN_TRACK_GAIN')).assertEqual(LoudnessSourceKind.REPLAYGAIN_TRACK);
      expect(loudnessSourceKind('replaygain_album_gain')).assertEqual(LoudnessSourceKind.REPLAYGAIN_ALBUM);
      expect(loudnessSourceKind('R128_TRACK_GAIN')).assertEqual(LoudnessSourceKind.R128_TRACK);
      expect(loudnessSourceKind('r128_album_gain')).assertEqual(LoudnessSourceKind.R128_ALBUM);
      expect(loudnessSourceKind('measured-v2')).assertEqual(LoudnessSourceKind.LEGACY_MEASURED);
      expect(loudnessSourceKind('measured-v3')).assertEqual(LoudnessSourceKind.MEASURED_V3);
      expect(loudnessSourceKind('MEASURED-V3-NATIVE')).assertEqual(LoudnessSourceKind.MEASURED_V3);
      expect(loudnessSourceKind('measured')).assertEqual(LoudnessSourceKind.LEGACY_MEASURED);
      expect(loudnessSourceKind('')).assertEqual(LoudnessSourceKind.NONE);
      expect(isCalibratedSource('measured-v2')).assertFalse();
      expect(isCalibratedSource('measured-v3')).assertTrue();
      expect(isCalibratedSource('measured')).assertFalse();
      expect(isCalibratedSource('R128_TRACK_GAIN')).assertTrue();
    });

    it('converts_tag_reference_to_target', 0, () => {
      expect(tagGainForTarget(-6, 'REPLAYGAIN_TRACK_GAIN', -14)).assertEqual(-2);
      expect(tagGainForTarget(-6, 'R128_TRACK_GAIN', -14)).assertEqual(3);
      expect(tagGainForTarget(-6, 'REPLAYGAIN_TRACK_GAIN', -19)).assertEqual(-7);
      expect(tagGainForTarget(-6, 'R128_TRACK_GAIN', -19)).assertEqual(-2);
    });

    it('limits_gain_by_peak', 0, () => {
      expect(peakLimitedGain(6, 1.0)).assertEqual(-1.5);
      expect(peakLimitedGain(6, 0.5)).assertEqual(4.5);
      expect(peakLimitedGain(10, 0)).assertEqual(3);
      expect(peakLimitedGain(-30, 1.0)).assertEqual(-24);
    });

    it('applies_gain_by_source', 0, () => {
      expect(appliedGain(-6, 'REPLAYGAIN_TRACK_GAIN', 0.5, -14)).assertEqual(-2);
      expect(appliedGain(-6, 'R128_TRACK_GAIN', 0.5, -14)).assertEqual(3);
      expect(appliedGain(6, 'REPLAYGAIN_TRACK_GAIN', 1.0, -14)).assertEqual(-1.5);
      expect(appliedGain(6, 'REPLAYGAIN_TRACK_GAIN', 0, -14)).assertEqual(3);
      expect(appliedGain(-5, 'measured-v2', 0.5, -14)).assertEqual(0);
      expect(appliedGain(-5, 'measured-v3', 0.5, -14)).assertEqual(-5);
      expect(appliedGain(-5, 'measured-v3', 0.5, -11)).assertEqual(-2);
      expect(appliedGain(-5, 'measured-v3', 0.5, -19)).assertEqual(-10);
      expect(appliedGain(6, 'measured-v3', 1.0, -14)).assertEqual(-1.5);
      expect(appliedGain(5, 'measured', 0.5, -14)).assertEqual(0);
    });

    it('converts_measured_lufs_to_canonical_gain', 0, () => {
      expect(canonicalGainFromLufs(-14)).assertEqual(0);
      expect(canonicalGainFromLufs(-20)).assertEqual(6);
      expect(canonicalGainFromLufs(-11)).assertEqual(-3);
      expect(canonicalGainFromLufs(-2)).assertEqual(-12);
      expect(canonicalGainFromLufs(-30)).assertEqual(12);
      expect(canonicalGainFromLufs(-50)).assertEqual(12);
      expect(canonicalGainFromLufs(-70)).assertUndefined();
      expect(canonicalGainFromLufs(-70.1)).assertUndefined();
      expect(canonicalGainFromLufs(0.1)).assertUndefined();
      expect(canonicalGainFromLufs(Number.NaN)).assertUndefined();
      expect(canonicalGainFromLufs(Number.POSITIVE_INFINITY)).assertUndefined();
    });

    it('parses_loudness_text_values', 0, () => {
      expect(parseLoudnessGainText('+3.00 dB', false)).assertEqual(3);
      expect(parseLoudnessGainText('-256', true)).assertEqual(-1);
      expect(parseLoudnessGainText('abc', false)).assertUndefined();
      expect(parseLoudnessGainText('99', false)).assertUndefined();
      expect(parseLoudnessPeakText('0.8')).assertEqual(0.8);
      expect(parseLoudnessPeakText('0')).assertEqual(0);
      expect(parseLoudnessPeakText('9')).assertEqual(0);
    });

    it('reads_custom_info_loudness_with_peak', 0, () => {
      const custom: Record<string, string> = {
        'replaygain_track_gain': '+4.5 dB',
        'replaygain_track_peak': '1.0'
      };
      const info: LoudnessTagInfo | undefined = readCustomLoudnessTag(custom);
      expect(info !== undefined).assertTrue();
      if (info === undefined) {
        return;
      }
      expect(info.source).assertEqual('REPLAYGAIN_TRACK_GAIN');
      expect(info.gainDb).assertEqual(4.5);
      expect(info.peak).assertEqual(1);
      expect(readCustomLoudnessTag(undefined) === undefined).assertTrue();
    });

    it('scans_replaygain_bytes_and_round_trips_encoding', 0, () => {
      const bytes: Uint8Array =
        asciiBytes('junk\nREPLAYGAIN_TRACK_GAIN=-6.5 dB\nREPLAYGAIN_TRACK_PEAK=0.95\njunk');
      const info: LoudnessTagInfo | undefined = scanLoudnessTagBytes(bytes);
      expect(info !== undefined).assertTrue();
      if (info === undefined) {
        return;
      }
      expect(info.source).assertEqual('REPLAYGAIN_TRACK_GAIN');
      expect(info.gainDb).assertEqual(-6.5);
      expect(info.peak).assertEqual(0.95);
      const encoded: string = encodeLoudnessTagInfo(info);
      const decoded: LoudnessTagInfo | undefined = decodeLoudnessTagInfo(encoded);
      expect(decoded !== undefined).assertTrue();
      if (decoded === undefined) {
        return;
      }
      expect(decoded.source).assertEqual(info.source);
      expect(decoded.gainDb).assertEqual(info.gainDb);
      expect(decoded.peak).assertEqual(info.peak);
      expect(encodeLoudnessTagInfo(undefined)).assertEqual('');
      expect(decodeLoudnessTagInfo('')).assertUndefined();
      expect(decodeLoudnessTagInfo('bad')).assertUndefined();
      expect(decodeLoudnessTagInfo('X|100|0')).assertUndefined();
      expect(scanLoudnessTagBytes(asciiBytes('no tags here')) === undefined).assertTrue();
    });
  });
}
