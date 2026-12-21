import { describe, expect, it } from '@ohos/hypium';
import { Song } from '../main/ets/model/Song';
import { hasTrustedLoudness } from '../main/ets/service/audio/AudioLoudnessMath';
import { LocalLoudnessResult } from '../main/ets/service/audio/LocalLoudnessResolver';
import {
  isLocalLibrarySong, needsPlaybackLoudnessScan, playbackLoudnessScanKey
} from '../main/ets/service/audio/LoudnessPlaybackRules';
import {
  PlaybackLoudnessController, PlaybackLoudnessHost
} from '../main/ets/viewmodel/controllers/PlaybackLoudnessController';

function makeSong(id: string): Song {
  const song: Song = new Song();
  song.id = id;
  song.title = id;
  song.filePath = `/music/${id}.mp3`;
  song.size = 100;
  song.modifiedAt = 1000;
  return song;
}

function setLoudness(song: Song, ready: boolean, gainDb: number, peak: number, source: string): void {
  song.loudnessReady = ready;
  song.loudnessGainDb = gainDb;
  song.loudnessPeak = peak;
  song.loudnessSource = source;
}

function makeResult(gainDb: number, source: string): LocalLoudnessResult {
  const result: LocalLoudnessResult = new LocalLoudnessResult();
  result.gainDb = gainDb;
  result.peak = 0.5;
  result.source = source;
  return result;
}

class DeferredScan {
  promise: Promise<LocalLoudnessResult | undefined>;
  private resolveFn: (value: LocalLoudnessResult | undefined) => void =
    (value: LocalLoudnessResult | undefined): void => {
    };
  private rejectFn: (reason: Error) => void = (reason: Error): void => {
  };

  constructor() {
    this.promise = new Promise<LocalLoudnessResult | undefined>(
      (resolve: (value: LocalLoudnessResult | undefined) => void,
        reject: (reason: Error) => void): void => {
        this.resolveFn = resolve;
        this.rejectFn = reject;
      });
  }

  resolve(value: LocalLoudnessResult | undefined): void {
    this.resolveFn(value);
  }

  reject(message: string): void {
    this.rejectFn(new Error(message));
  }
}

class FakePlaybackLoudnessHost {
  scans: string[] = [];
  deferreds: DeferredScan[] = [];
  appliedSongIds: string[] = [];
  appliedResults: LocalLoudnessResult[] = [];
  currentSongId: string = '';
  acceptResults: boolean = true;

  build(): PlaybackLoudnessHost {
    const host: PlaybackLoudnessHost = {
      scanLocal: (filePath: string): Promise<LocalLoudnessResult | undefined> =>
        this.scanLocal(filePath),
      isScanResultCurrent: (songId: string, key: string): boolean => {
        return this.acceptResults && songId === this.currentSongId && key.length > 0;
      },
      applyLoudness: (songId: string, result: LocalLoudnessResult): void => {
        this.appliedSongIds.push(songId);
        this.appliedResults.push(result);
      }
    };
    return host;
  }

  private scanLocal(filePath: string): Promise<LocalLoudnessResult | undefined> {
    this.scans.push(filePath);
    const deferred: DeferredScan = new DeferredScan();
    this.deferreds.push(deferred);
    return deferred.promise;
  }
}

async function flushAsync(): Promise<void> {
  for (let i = 0; i < 6; i++) {
    await Promise.resolve();
  }
}

export default function playbackLoudnessTest() {
  describe('playback_loudness', () => {
    it('checks_trusted_loudness_fields', 0, () => {
      expect(hasTrustedLoudness(true, -5, 0.5, 'measured-v3')).assertTrue();
      expect(hasTrustedLoudness(true, -5, 0.5, 'REPLAYGAIN_TRACK_GAIN')).assertTrue();
      expect(hasTrustedLoudness(true, -5, 0.5, 'measured-v2')).assertFalse();
      expect(hasTrustedLoudness(false, -5, 0.5, 'measured-v3')).assertFalse();
      expect(hasTrustedLoudness(true, Number.NaN, 0.5, 'measured-v3')).assertFalse();
    });

    it('classifies_local_playback_scan_needs', 0, () => {
      const uncalibrated: Song = makeSong('a');
      expect(isLocalLibrarySong(uncalibrated)).assertTrue();
      expect(needsPlaybackLoudnessScan(uncalibrated)).assertTrue();
      setLoudness(uncalibrated, true, -5, 0.5, 'measured-v2');
      expect(needsPlaybackLoudnessScan(uncalibrated)).assertTrue();
      setLoudness(uncalibrated, true, -5, 0.5, 'measured');
      expect(needsPlaybackLoudnessScan(uncalibrated)).assertTrue();
      setLoudness(uncalibrated, true, -5, 0.5, 'measured-v3');
      expect(needsPlaybackLoudnessScan(uncalibrated)).assertFalse();
      setLoudness(uncalibrated, true, -6, 0.3, 'REPLAYGAIN_TRACK_GAIN');
      expect(needsPlaybackLoudnessScan(uncalibrated)).assertFalse();

      const cloudOnly: Song = makeSong('cloud');
      cloudOnly.cloudOnly = true;
      expect(isLocalLibrarySong(cloudOnly)).assertFalse();
      expect(needsPlaybackLoudnessScan(cloudOnly)).assertFalse();
      const remoteOnly: Song = makeSong('remote');
      remoteOnly.remoteOnly = true;
      expect(isLocalLibrarySong(remoteOnly)).assertFalse();
      expect(needsPlaybackLoudnessScan(remoteOnly)).assertFalse();
      const noPath: Song = makeSong('empty');
      noPath.filePath = '';
      expect(isLocalLibrarySong(noPath)).assertFalse();

      const key: string = playbackLoudnessScanKey(uncalibrated);
      expect(key).assertEqual('a:/music/a.mp3:100:1000');
      uncalibrated.size = 200;
      expect(playbackLoudnessScanKey(uncalibrated) !== key).assertTrue();
    });

    it('applies_scan_result_and_dedupes_inflight', 0, async () => {
      const host: FakePlaybackLoudnessHost = new FakePlaybackLoudnessHost();
      host.currentSongId = 'a';
      const controller: PlaybackLoudnessController =
        new PlaybackLoudnessController(host.build());
      const song: Song = makeSong('a');
      controller.onLocalPlaybackStarted(song);
      controller.onLocalPlaybackStarted(song);
      expect(host.scans.length).assertEqual(1);
      host.deferreds[0].resolve(makeResult(-4.5, 'measured-v3'));
      await flushAsync();
      expect(host.appliedSongIds.length).assertEqual(1);
      expect(host.appliedSongIds[0]).assertEqual('a');
      expect(host.appliedResults[0].gainDb).assertEqual(-4.5);
      expect(host.appliedResults[0].source).assertEqual('measured-v3');
    });

    it('queues_latest_pending_song_after_active_scan', 0, async () => {
      const host: FakePlaybackLoudnessHost = new FakePlaybackLoudnessHost();
      host.currentSongId = 'a';
      const controller: PlaybackLoudnessController =
        new PlaybackLoudnessController(host.build());
      const songA: Song = makeSong('a');
      const songB: Song = makeSong('b');
      const songC: Song = makeSong('c');
      controller.onLocalPlaybackStarted(songA);
      controller.onLocalPlaybackStarted(songB);
      controller.onLocalPlaybackStarted(songC);
      expect(host.scans.length).assertEqual(1);
      expect(host.scans[0]).assertEqual('/music/a.mp3');
      host.deferreds[0].resolve(makeResult(-3, 'measured-v3'));
      await flushAsync();
      expect(host.scans.length).assertEqual(2);
      expect(host.scans[1]).assertEqual('/music/c.mp3');
      expect(host.appliedSongIds.length).assertEqual(1);
      host.currentSongId = 'c';
      host.deferreds[1].resolve(makeResult(-2, 'measured-v3'));
      await flushAsync();
      expect(host.appliedSongIds.length).assertEqual(2);
      expect(host.appliedSongIds[1]).assertEqual('c');
    });

    it('drops_stale_result_after_song_switch', 0, async () => {
      const host: FakePlaybackLoudnessHost = new FakePlaybackLoudnessHost();
      host.currentSongId = 'b';
      const controller: PlaybackLoudnessController =
        new PlaybackLoudnessController(host.build());
      controller.onLocalPlaybackStarted(makeSong('a'));
      host.deferreds[0].resolve(makeResult(-3, 'measured-v3'));
      await flushAsync();
      expect(host.appliedSongIds.length).assertEqual(0);
    });

    it('suppresses_failed_scan_until_file_changes', 0, async () => {
      const host: FakePlaybackLoudnessHost = new FakePlaybackLoudnessHost();
      host.currentSongId = 'a';
      const controller: PlaybackLoudnessController =
        new PlaybackLoudnessController(host.build());
      const song: Song = makeSong('a');
      controller.onLocalPlaybackStarted(song);
      host.deferreds[0].resolve(undefined);
      await flushAsync();
      expect(host.scans.length).assertEqual(1);
      controller.onLocalPlaybackStarted(song);
      expect(host.scans.length).assertEqual(1);
      song.size = 1024;
      controller.onLocalPlaybackStarted(song);
      expect(host.scans.length).assertEqual(2);
      host.deferreds[1].resolve(makeResult(1.5, 'measured-v3'));
      await flushAsync();
      expect(host.appliedSongIds.length).assertEqual(1);
    });

    it('treats_scan_exception_as_failure', 0, async () => {
      const host: FakePlaybackLoudnessHost = new FakePlaybackLoudnessHost();
      host.currentSongId = 'a';
      const controller: PlaybackLoudnessController =
        new PlaybackLoudnessController(host.build());
      const song: Song = makeSong('a');
      controller.onLocalPlaybackStarted(song);
      host.deferreds[0].reject('boom');
      await flushAsync();
      expect(host.appliedSongIds.length).assertEqual(0);
      controller.onLocalPlaybackStarted(song);
      expect(host.scans.length).assertEqual(1);
    });

    it('ignores_late_result_after_dispose', 0, async () => {
      const host: FakePlaybackLoudnessHost = new FakePlaybackLoudnessHost();
      host.currentSongId = 'a';
      const controller: PlaybackLoudnessController =
        new PlaybackLoudnessController(host.build());
      controller.onLocalPlaybackStarted(makeSong('a'));
      controller.dispose();
      host.deferreds[0].resolve(makeResult(-3, 'measured-v3'));
      await flushAsync();
      expect(host.appliedSongIds.length).assertEqual(0);
    });

    it('skips_trusted_and_non_local_songs', 0, async () => {
      const host: FakePlaybackLoudnessHost = new FakePlaybackLoudnessHost();
      const controller: PlaybackLoudnessController =
        new PlaybackLoudnessController(host.build());
      const trusted: Song = makeSong('trusted');
      setLoudness(trusted, true, -5, 0.5, 'measured-v3');
      const cloudOnly: Song = makeSong('cloud');
      cloudOnly.cloudOnly = true;
      const remoteOnly: Song = makeSong('remote');
      remoteOnly.remoteOnly = true;
      controller.onLocalPlaybackStarted(undefined);
      controller.onLocalPlaybackStarted(trusted);
      controller.onLocalPlaybackStarted(cloudOnly);
      controller.onLocalPlaybackStarted(remoteOnly);
      await flushAsync();
      expect(host.scans.length).assertEqual(0);
    });
  });
}
