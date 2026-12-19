import { describe, expect, it } from '@ohos/hypium';
import {
  clampLoudnessTarget, LOUDNESS_TARGET_STANDARD, loudnessModeIndex, loudnessModeTarget, loudnessTargetIndex
} from '../main/ets/model/LoudnessTarget';
import {
  appliedGain, computeCanonicalGain, estimateLoudnessLufs, isCalibratedSource, loudnessSourceKind,
  LoudnessSourceKind, peakLimitedGain, tagGainForTarget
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

function eightSamples(value: number): number[] {
  const samples: number[] = [];
  for (let i = 0; i < 8; i++) {
    samples.push(value);
  }
  return samples;
}

export default function audioLoudnessTest() {
  describe('audio_loudness', () => {
    it('maps_target_to_nearest_level', 0, () => {
      expect(LOUDNESS_TARGET_STANDARD).assertEqual(-14);
      expect(clampLoudnessTarget(-18)).assertEqual(-19);
      expect(clampLoudnessTarget(-15)).assertEqual(-14);
      expect(clampLoudnessTarget(-12)).assertEqual(-11);
      expect(clampLoudnessTarget(Number.NaN)).assertEqual(-14);
      expect(loudnessTargetIndex(-19)).assertEqual(0);
      expect(loudnessTargetIndex(-14)).assertEqual(1);
      expect(loudnessTargetIndex(-11)).assertEqual(2);
    });

    it('maps_dropdown_mode_to_target', 0, () => {
      expect(loudnessModeIndex(false, -11)).assertEqual(0);
      expect(loudnessModeIndex(true, -19)).assertEqual(1);
      expect(loudnessModeIndex(true, -14)).assertEqual(2);
      expect(loudnessModeIndex(true, -11)).assertEqual(3);
      expect(loudnessModeTarget(0)).assertUndefined();
      expect(loudnessModeTarget(1)).assertEqual(-19);
      expect(loudnessModeTarget(2)).assertEqual(-14);
      expect(loudnessModeTarget(3)).assertEqual(-11);
      expect(loudnessModeTarget(4)).assertUndefined();
    });

    it('classifies_source_kinds', 0, () => {
      expect(loudnessSourceKind('REPLAYGAIN_TRACK_GAIN')).assertEqual(LoudnessSourceKind.REPLAYGAIN_TRACK);
      expect(loudnessSourceKind('replaygain_album_gain')).assertEqual(LoudnessSourceKind.REPLAYGAIN_ALBUM);
      expect(loudnessSourceKind('R128_TRACK_GAIN')).assertEqual(LoudnessSourceKind.R128_TRACK);
      expect(loudnessSourceKind('r128_album_gain')).assertEqual(LoudnessSourceKind.R128_ALBUM);
      expect(loudnessSourceKind('measured-v2')).assertEqual(LoudnessSourceKind.MEASURED_V2);
      expect(loudnessSourceKind('measured')).assertEqual(LoudnessSourceKind.LEGACY_MEASURED);
      expect(loudnessSourceKind('')).assertEqual(LoudnessSourceKind.NONE);
      expect(isCalibratedSource('measured-v2')).assertTrue();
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
      expect(appliedGain(-5, 'measured-v2', 0.5, -14)).assertEqual(-5);
      expect(appliedGain(5, 'measured', 0.5, -14)).assertEqual(0);
    });

    it('estimates_loudness_with_gating', 0, () => {
      const lufs: number | undefined = estimateLoudnessLufs(eightSamples(-20));
      expect(lufs !== undefined).assertTrue();
      if (lufs === undefined) {
        return;
      }
      expect(Math.abs(lufs - (-29.5)) < 0.2).assertTrue();
      expect(estimateLoudnessLufs(eightSamples(-80))).assertUndefined();
      expect(computeCanonicalGain(eightSamples(-10))).assertEqual(5.5);
      expect(computeCanonicalGain(eightSamples(-20))).assertEqual(12);
      expect(computeCanonicalGain(eightSamples(-80))).assertUndefined();
    });

    it('gates_quiet_samples_relative_to_integrated_loudness', 0, () => {
      const mixed: number[] = eightSamples(-20).concat(eightSamples(-35));
      const lufs: number | undefined = estimateLoudnessLufs(mixed);
      expect(lufs !== undefined).assertTrue();
      if (lufs === undefined) {
        return;
      }
      expect(Math.abs(lufs - (-29.5)) < 0.2).assertTrue();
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
