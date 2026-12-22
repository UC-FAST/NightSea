import { describe, expect, it } from '@ohos/hypium';
import { Song } from '../main/ets/model/Song';
import { LocalLoudnessResult } from '../main/ets/service/audio/LocalLoudnessResolver';
import {
  LoudnessCalibrationController, LoudnessCalibrationHost
} from '../main/ets/viewmodel/controllers/LoudnessCalibrationController';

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

class DeferredCalibrationScan {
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

class FakeCalibrationHost {
  scans: string[] = [];
  deferreds: DeferredCalibrationScan[] = [];
  appliedSongIds: string[] = [];
  appliedResults: LocalLoudnessResult[] = [];
  progressProcessed: number[] = [];
  progressTotal: number[] = [];
  progressRunning: boolean[] = [];
  finishedCount: number = 0;
  staleSongIds: Set<string> = new Set<string>();

  build(): LoudnessCalibrationHost {
    return {
      scanLocal: (filePath: string): Promise<LocalLoudnessResult | undefined> =>
        this.scanLocal(filePath),
      isScanResultCurrent: (songId: string, key: string): boolean =>
        key.length > 0 && !this.staleSongIds.has(songId),
      applyLoudness: (songId: string, result: LocalLoudnessResult): void => {
        this.appliedSongIds.push(songId);
        this.appliedResults.push(result);
      },
      onProgress: (processed: number, total: number, running: boolean): void => {
        this.progressProcessed.push(processed);
        this.progressTotal.push(total);
        this.progressRunning.push(running);
      },
      onFinished: (): void => {
        this.finishedCount++;
      }
    };
  }

  private scanLocal(filePath: string): Promise<LocalLoudnessResult | undefined> {
    this.scans.push(filePath);
    const deferred: DeferredCalibrationScan = new DeferredCalibrationScan();
    this.deferreds.push(deferred);
    return deferred.promise;
  }
}

async function flushAsync(): Promise<void> {
  for (let i = 0; i < 12; i++) {
    await Promise.resolve();
  }
}

export default function loudnessCalibrationTest() {
  describe('loudness_calibration', () => {
    it('counts_pending_local_uncalibrated_songs', 0, () => {
      const host: FakeCalibrationHost = new FakeCalibrationHost();
      const controller: LoudnessCalibrationController =
        new LoudnessCalibrationController(host.build());
      const trusted: Song = makeSong('trusted');
      setLoudness(trusted, true, -5, 0.5, 'measured-v3');
      const tagged: Song = makeSong('tagged');
      setLoudness(tagged, true, -3, 0.8, 'REPLAYGAIN_TRACK_GAIN');
      const uncalibrated: Song = makeSong('uncalibrated');
      const legacyV2: Song = makeSong('v2');
      setLoudness(legacyV2, true, -4, 0.6, 'measured-v2');
      const cloudOnly: Song = makeSong('cloud');
      cloudOnly.cloudOnly = true;
      const remoteOnly: Song = makeSong('remote');
      remoteOnly.remoteOnly = true;
      const emptyPath: Song = makeSong('empty');
      emptyPath.filePath = '';
      const songs: Song[] = [trusted, tagged, uncalibrated, legacyV2, cloudOnly, remoteOnly, emptyPath];
      expect(controller.pendingCount(songs)).assertEqual(2);

      const keyBefore: string = `${uncalibrated.size}:${uncalibrated.modifiedAt}`;
      uncalibrated.size = 200;
      expect(`${uncalibrated.size}:${uncalibrated.modifiedAt}` !== keyBefore).assertTrue();
    });

    it('scans_sequentially_reports_progress_and_ignores_duplicate_start', 0, async () => {
      const host: FakeCalibrationHost = new FakeCalibrationHost();
      const controller: LoudnessCalibrationController =
        new LoudnessCalibrationController(host.build());
      const songs: Song[] = [makeSong('a'), makeSong('b')];
      expect(controller.start(songs)).assertTrue();
      expect(controller.isRunning()).assertTrue();
      expect(controller.start(songs)).assertFalse();
      expect(host.scans.length).assertEqual(1);
      expect(host.scans[0]).assertEqual('/music/a.mp3');
      expect(host.progressProcessed[0]).assertEqual(0);
      expect(host.progressTotal[0]).assertEqual(2);
      expect(host.progressRunning[0]).assertTrue();

      host.deferreds[0].resolve(makeResult(-4.5, 'measured-v3'));
      await flushAsync();
      expect(host.appliedSongIds.length).assertEqual(1);
      expect(host.appliedSongIds[0]).assertEqual('a');
      expect(host.appliedResults[0].gainDb).assertEqual(-4.5);
      expect(host.scans.length).assertEqual(2);
      expect(host.scans[1]).assertEqual('/music/b.mp3');
      expect(host.progressProcessed[1]).assertEqual(1);

      host.deferreds[1].resolve(makeResult(-2, 'measured-v3'));
      await flushAsync();
      expect(host.appliedSongIds.length).assertEqual(2);
      expect(host.appliedSongIds[1]).assertEqual('b');
      expect(host.finishedCount).assertEqual(1);
      expect(controller.isRunning()).assertFalse();
      const last: number = host.progressProcessed.length - 1;
      expect(host.progressProcessed[last]).assertEqual(2);
      expect(host.progressTotal[last]).assertEqual(2);
      expect(host.progressRunning[last]).assertFalse();
      expect(controller.pendingCount(songs)).assertEqual(0);
      expect(controller.start(songs)).assertFalse();
    });

    it('skips_stale_result_and_applies_next', 0, async () => {
      const host: FakeCalibrationHost = new FakeCalibrationHost();
      const controller: LoudnessCalibrationController =
        new LoudnessCalibrationController(host.build());
      const songs: Song[] = [makeSong('a'), makeSong('b')];
      expect(controller.start(songs)).assertTrue();
      host.staleSongIds.add('a');
      host.deferreds[0].resolve(makeResult(-3, 'measured-v3'));
      await flushAsync();
      expect(host.appliedSongIds.length).assertEqual(0);
      expect(host.scans.length).assertEqual(2);
      expect(host.scans[1]).assertEqual('/music/b.mp3');
      host.deferreds[1].resolve(makeResult(1.5, 'measured-v3'));
      await flushAsync();
      expect(host.appliedSongIds.length).assertEqual(1);
      expect(host.appliedSongIds[0]).assertEqual('b');
      expect(host.finishedCount).assertEqual(1);
      expect(controller.pendingCount(songs)).assertEqual(0);
    });

    it('continues_after_failure_and_allows_new_or_modified_songs', 0, async () => {
      const host: FakeCalibrationHost = new FakeCalibrationHost();
      const controller: LoudnessCalibrationController =
        new LoudnessCalibrationController(host.build());
      const songA: Song = makeSong('a');
      const songB: Song = makeSong('b');
      const songs: Song[] = [songA, songB];
      expect(controller.start(songs)).assertTrue();
      host.deferreds[0].resolve(undefined);
      await flushAsync();
      expect(host.scans.length).assertEqual(2);
      host.deferreds[1].reject('boom');
      await flushAsync();
      expect(host.appliedSongIds.length).assertEqual(0);
      expect(host.finishedCount).assertEqual(1);
      expect(controller.pendingCount(songs)).assertEqual(0);

      const songC: Song = makeSong('c');
      songs.push(songC);
      expect(controller.pendingCount(songs)).assertEqual(1);
      songA.size = 300;
      expect(controller.pendingCount(songs)).assertEqual(2);
      expect(controller.start(songs)).assertTrue();
      expect(host.scans.length).assertEqual(3);
      host.deferreds[2].resolve(makeResult(2, 'measured-v3'));
      await flushAsync();
      expect(host.appliedSongIds.length).assertEqual(1);
      expect(host.appliedSongIds[0]).assertEqual('a');
      expect(host.scans.length).assertEqual(4);
      host.deferreds[3].resolve(makeResult(1, 'measured-v3'));
      await flushAsync();
      expect(host.finishedCount).assertEqual(2);
      expect(controller.pendingCount(songs)).assertEqual(0);
    });

    it('dispose_stops_apply_and_finish', 0, async () => {
      const host: FakeCalibrationHost = new FakeCalibrationHost();
      const controller: LoudnessCalibrationController =
        new LoudnessCalibrationController(host.build());
      const songs: Song[] = [makeSong('a')];
      expect(controller.start(songs)).assertTrue();
      controller.dispose();
      expect(controller.isRunning()).assertFalse();
      host.deferreds[0].resolve(makeResult(-3, 'measured-v3'));
      await flushAsync();
      expect(host.appliedSongIds.length).assertEqual(0);
      expect(host.finishedCount).assertEqual(0);
      expect(host.progressRunning[host.progressRunning.length - 1]).assertFalse();
    });

    it('start_without_pending_returns_false_and_no_callbacks', 0, async () => {
      const host: FakeCalibrationHost = new FakeCalibrationHost();
      const controller: LoudnessCalibrationController =
        new LoudnessCalibrationController(host.build());
      const trusted: Song = makeSong('trusted');
      setLoudness(trusted, true, -5, 0.5, 'measured-v3');
      const cloudOnly: Song = makeSong('cloud');
      cloudOnly.cloudOnly = true;
      expect(controller.start([trusted, cloudOnly])).assertFalse();
      await flushAsync();
      expect(host.scans.length).assertEqual(0);
      expect(host.finishedCount).assertEqual(0);
      expect(host.progressProcessed.length).assertEqual(0);
      expect(controller.isRunning()).assertFalse();
    });
  });
}
