import { describe, expect, it } from '@ohos/hypium';
import { Song } from '../main/ets/model/Song';
import { SongFileRow } from '../main/ets/model/SongFileRow';
import { SongMetaRow } from '../main/ets/model/SongMetaRow';
import {
  canonicalGainFromLufs, LOUDNESS_CANONICAL_TARGET_LUFS, tagGainForTarget
} from '../main/ets/service/audio/AudioLoudnessMath';
import { buildCloudOnlySong } from '../main/ets/service/cloud/CloudLibraryMerge';
import { CloudSyncRows } from '../main/ets/service/cloud/CloudSyncRows';
import {
  adoptTrustedLoudnessFromSong, applyCloudLoudnessToLocalSong, applySongLoudnessToMetaRow,
  CloudLoudnessValues, cloudLufsForSong, cloudPeakForSong, hasCloudLoudness,
  isSyncableLoudnessSource, localSongHasTrustedLoudness, mergeCloudLoudnessOnMetaWrite,
  needsCloudLoudnessResolve
} from '../main/ets/service/cloud/LoudnessCloudRules';

function makeSong(): Song {
  return new Song();
}

function makeMeta(): SongMetaRow {
  const meta: SongMetaRow = new SongMetaRow();
  meta.songKey = 'v1:test';
  meta.title = 'Title';
  meta.artist = 'Artist';
  meta.album = 'Album';
  meta.durationSec = 60;
  meta.sizeBytes = 1024;
  meta.contentHash = 'v1:test';
  meta.folder = 'Music';
  meta.updatedAt = 100;
  return meta;
}

function setSongLoudness(song: Song, gainDb: number, peak: number, source: string): void {
  song.loudnessGainDb = gainDb;
  song.loudnessPeak = peak;
  song.loudnessReady = true;
  song.loudnessSource = source;
}

function setCloudLoudness(meta: SongMetaRow, lufs: number, peak: number): void {
  meta.loudnessReady = true;
  meta.loudnessLufs = lufs;
  meta.loudnessPeak = peak;
}

export default function loudnessCloudSyncTest() {
  describe('loudness_cloud_sync', () => {
    it('classifies_syncable_sources', 0, () => {
      expect(isSyncableLoudnessSource('REPLAYGAIN_TRACK_GAIN')).assertTrue();
      expect(isSyncableLoudnessSource('replaygain_album_gain')).assertTrue();
      expect(isSyncableLoudnessSource('R128_TRACK_GAIN')).assertTrue();
      expect(isSyncableLoudnessSource('R128_ALBUM_GAIN')).assertTrue();
      expect(isSyncableLoudnessSource('measured-v3')).assertTrue();
      expect(isSyncableLoudnessSource('MEASURED-V3')).assertTrue();
      expect(isSyncableLoudnessSource('measured-v2')).assertFalse();
      expect(isSyncableLoudnessSource('measured')).assertFalse();
      expect(isSyncableLoudnessSource('')).assertFalse();
    });

    it('converts_trusted_loudness_to_cloud_lufs', 0, () => {
      expect(cloudLufsForSong(-6, 'REPLAYGAIN_TRACK_GAIN')).assertEqual(-12);
      expect(cloudLufsForSong(-5, 'R128_TRACK_GAIN')).assertEqual(-18);
      expect(cloudLufsForSong(6.7, 'measured-v3')).assertEqual(-20.7);
      expect(cloudLufsForSong(12, 'measured-v3')).assertEqual(-26);
      expect(cloudLufsForSong(5, 'measured-v2')).assertUndefined();
      expect(cloudLufsForSong(5, 'measured')).assertUndefined();
      expect(cloudLufsForSong(Number.NaN, 'measured-v3')).assertUndefined();
      expect(cloudLufsForSong(-100, 'measured-v3')).assertUndefined();
      expect(cloudLufsForSong(-20, 'REPLAYGAIN_TRACK_GAIN')).assertUndefined();
      // 标签 raw gain -> LUFS -> 本地规范增益，与直接按标签换算到 -14 目标一致。
      const replayGainLufs: number | undefined = cloudLufsForSong(-6, 'REPLAYGAIN_TRACK_GAIN');
      expect(replayGainLufs !== undefined).assertTrue();
      if (replayGainLufs !== undefined) {
        expect(canonicalGainFromLufs(replayGainLufs))
          .assertEqual(tagGainForTarget(-6, 'REPLAYGAIN_TRACK_GAIN', -14));
      }
      const r128Lufs: number | undefined = cloudLufsForSong(-5, 'R128_TRACK_GAIN');
      expect(r128Lufs !== undefined).assertTrue();
      if (r128Lufs !== undefined) {
        expect(canonicalGainFromLufs(r128Lufs))
          .assertEqual(tagGainForTarget(-5, 'R128_TRACK_GAIN', -14));
      }
      expect(LOUDNESS_CANONICAL_TARGET_LUFS).assertEqual(-14);
    });

    it('sanitizes_cloud_peak', 0, () => {
      expect(cloudPeakForSong(0)).assertEqual(0);
      expect(cloudPeakForSong(0.89)).assertEqual(0.89);
      expect(cloudPeakForSong(-1)).assertEqual(0);
      expect(cloudPeakForSong(Number.NaN)).assertEqual(0);
      expect(cloudPeakForSong(Number.POSITIVE_INFINITY)).assertEqual(0);
    });

    it('writes_only_trusted_loudness_to_song_meta', 0, () => {
      const song: Song = makeSong();
      setSongLoudness(song, -6, 0.5, 'REPLAYGAIN_TRACK_GAIN');
      const row: SongMetaRow = makeMeta();
      applySongLoudnessToMetaRow(row, song);
      expect(row.loudnessReady).assertTrue();
      expect(row.loudnessLufs).assertEqual(-12);
      expect(row.loudnessPeak).assertEqual(0.5);

      const measured: Song = makeSong();
      setSongLoudness(measured, 6.7, 0.1, 'measured-v3');
      const measuredRow: SongMetaRow = makeMeta();
      applySongLoudnessToMetaRow(measuredRow, measured);
      expect(measuredRow.loudnessReady).assertTrue();
      expect(measuredRow.loudnessLufs).assertEqual(-20.7);
      expect(measuredRow.loudnessPeak).assertEqual(0.1);

      const v2: Song = makeSong();
      setSongLoudness(v2, 5, 0.3, 'measured-v2');
      const v2Row: SongMetaRow = makeMeta();
      applySongLoudnessToMetaRow(v2Row, v2);
      expect(v2Row.loudnessReady).assertFalse();
      expect(v2Row.loudnessLufs).assertEqual(0);
      expect(v2Row.loudnessPeak).assertEqual(0);

      const empty: Song = makeSong();
      const emptyRow: SongMetaRow = makeMeta();
      applySongLoudnessToMetaRow(emptyRow, empty);
      expect(emptyRow.loudnessReady).assertFalse();
    });

    it('preserves_existing_cloud_loudness_when_incoming_empty', 0, () => {
      const kept: CloudLoudnessValues =
        mergeCloudLoudnessOnMetaWrite(false, 0, 0, true, -15, 0.8);
      expect(kept.ready).assertTrue();
      expect(kept.lufs).assertEqual(-15);
      expect(kept.peak).assertEqual(0.8);

      const replaced: CloudLoudnessValues =
        mergeCloudLoudnessOnMetaWrite(true, -12, 0.5, true, -15, 0.8);
      expect(replaced.ready).assertTrue();
      expect(replaced.lufs).assertEqual(-12);
      expect(replaced.peak).assertEqual(0.5);

      const none: CloudLoudnessValues =
        mergeCloudLoudnessOnMetaWrite(false, 0, 0, false, 0, 0);
      expect(none.ready).assertFalse();

      const invalidIncoming: CloudLoudnessValues =
        mergeCloudLoudnessOnMetaWrite(true, 5, 0.5, true, -15, 0.8);
      expect(invalidIncoming.ready).assertTrue();
      expect(invalidIncoming.lufs).assertEqual(-15);
    });

    it('applies_cloud_loudness_only_when_local_untrusted', 0, () => {
      const meta: SongMetaRow = makeMeta();
      setCloudLoudness(meta, -12, 0.5);
      expect(hasCloudLoudness(meta)).assertTrue();

      const fresh: Song = makeSong();
      expect(applyCloudLoudnessToLocalSong(fresh, meta)).assertTrue();
      expect(fresh.loudnessReady).assertTrue();
      expect(fresh.loudnessGainDb).assertEqual(-2);
      expect(fresh.loudnessPeak).assertEqual(0.5);
      expect(fresh.loudnessSource).assertEqual('measured-v3');

      const v2: Song = makeSong();
      setSongLoudness(v2, 5, 0.3, 'measured-v2');
      expect(needsCloudLoudnessResolve(v2)).assertTrue();
      expect(applyCloudLoudnessToLocalSong(v2, meta)).assertTrue();
      expect(v2.loudnessGainDb).assertEqual(-2);
      expect(v2.loudnessSource).assertEqual('measured-v3');

      const tagged: Song = makeSong();
      setSongLoudness(tagged, -6, 0.5, 'REPLAYGAIN_TRACK_GAIN');
      expect(applyCloudLoudnessToLocalSong(tagged, meta)).assertFalse();
      expect(tagged.loudnessGainDb).assertEqual(-6);
      expect(tagged.loudnessSource).assertEqual('REPLAYGAIN_TRACK_GAIN');

      const measured: Song = makeSong();
      setSongLoudness(measured, 3.3, 0.4, 'measured-v3');
      expect(applyCloudLoudnessToLocalSong(measured, meta)).assertFalse();
      expect(measured.loudnessGainDb).assertEqual(3.3);

      const emptyMeta: SongMetaRow = makeMeta();
      const target: Song = makeSong();
      expect(applyCloudLoudnessToLocalSong(target, emptyMeta)).assertFalse();
      expect(target.loudnessReady).assertFalse();

      const invalidMeta: SongMetaRow = makeMeta();
      setCloudLoudness(invalidMeta, 5, 0.5);
      expect(hasCloudLoudness(invalidMeta)).assertFalse();
      const invalidTarget: Song = makeSong();
      expect(applyCloudLoudnessToLocalSong(invalidTarget, invalidMeta)).assertFalse();
      expect(invalidTarget.loudnessReady).assertFalse();
    });

    it('adopts_candidate_loudness_only_when_local_untrusted', 0, () => {
      const candidate: Song = makeSong();
      setSongLoudness(candidate, 6.7, 0.1, 'measured-v3');
      const v2: Song = makeSong();
      setSongLoudness(v2, 5, 0.3, 'measured-v2');
      expect(adoptTrustedLoudnessFromSong(v2, candidate)).assertTrue();
      expect(v2.loudnessGainDb).assertEqual(6.7);
      expect(v2.loudnessSource).assertEqual('measured-v3');

      const tagged: Song = makeSong();
      setSongLoudness(tagged, -6, 0.5, 'REPLAYGAIN_TRACK_GAIN');
      expect(adoptTrustedLoudnessFromSong(tagged, candidate)).assertFalse();
      expect(tagged.loudnessGainDb).assertEqual(-6);
    });

    it('maps_cloud_loudness_into_cloud_only_song_and_signature', 0, () => {
      const meta: SongMetaRow = makeMeta();
      setCloudLoudness(meta, -20.7, 0.1);
      const row: SongFileRow = new SongFileRow();
      row.songKey = 'v1:test';
      row.cloudPath = 'audio/a.mp3';
      row.sizeBytes = 1024;
      row.updatedAt = 100;
      const song: Song = buildCloudOnlySong(meta, row, 999);
      expect(song.loudnessReady).assertTrue();
      expect(song.loudnessGainDb).assertEqual(6.7);
      expect(song.loudnessPeak).assertEqual(0.1);
      expect(song.loudnessSource).assertEqual('measured-v3');

      const emptyMeta: SongMetaRow = makeMeta();
      const emptySong: Song = buildCloudOnlySong(emptyMeta, row, 999);
      expect(emptySong.loudnessReady).assertFalse();

      const fullRow: SongMetaRow = makeMeta();
      setCloudLoudness(fullRow, -12, 0.5);
      const emptyRow: SongMetaRow = makeMeta();
      expect(CloudSyncRows.songMetaSignatureOf(fullRow) !== CloudSyncRows.songMetaSignatureOf(emptyRow))
        .assertTrue();
      const changedRow: SongMetaRow = makeMeta();
      setCloudLoudness(changedRow, -11, 0.5);
      expect(CloudSyncRows.songMetaSignatureOf(changedRow) !== CloudSyncRows.songMetaSignatureOf(fullRow))
        .assertTrue();
    });
  });
}
