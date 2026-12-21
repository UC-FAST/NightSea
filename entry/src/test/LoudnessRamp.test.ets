import { describe, expect, it } from '@ohos/hypium';
import { LoudnessRampHost, runLoudnessGainRamp } from '../main/ets/service/audio/LoudnessRampRunner';

class FakeRampHost {
  gains: number[] = [];
  appliedGains: number[] = [];
  failures: string[] = [];
  active: boolean = true;
  shouldResolve: boolean = false;
  shouldReject: boolean = false;
  stopAfterFirst: boolean = false;

  build(): LoudnessRampHost {
    const host: LoudnessRampHost = {
      isActive: (): boolean => this.active,
      applyGain: (gainDb: number): Promise<void> => this.applyGain(gainDb),
      onGainApplied: (gainDb: number): void => {
        this.appliedGains.push(gainDb);
        if (this.stopAfterFirst) {
          this.active = false;
        }
      },
      onGainFailed: (message: string): void => {
        this.failures.push(message);
      }
    };
    return host;
  }

  private applyGain(gainDb: number): Promise<void> {
    this.gains.push(gainDb);
    return new Promise<void>((resolve: () => void, reject: (reason: Error) => void): void => {
      if (this.shouldReject) {
        reject(new Error('boom'));
        return;
      }
      if (this.shouldResolve) {
        resolve();
      }
    });
  }
}

export default function loudnessRampTest() {
  describe('loudness_ramp', () => {
    it('ramps_all_steps_with_unsettled_gain_promise', 0, async () => {
      const fake: FakeRampHost = new FakeRampHost();
      await runLoudnessGainRamp(0, -1.5, fake.build());
      expect(fake.gains.length).assertEqual(3);
      expect(fake.gains[0]).assertEqual(-0.5);
      expect(fake.gains[1]).assertEqual(-1);
      expect(fake.gains[2]).assertEqual(-1.5);
      expect(fake.appliedGains.length).assertEqual(3);
      expect(fake.appliedGains[2]).assertEqual(-1.5);
      expect(fake.failures.length).assertEqual(0);
    });

    it('applies_single_step_for_tiny_delta', 0, async () => {
      const fake: FakeRampHost = new FakeRampHost();
      await runLoudnessGainRamp(0, -0.04, fake.build());
      expect(fake.gains.length).assertEqual(1);
      expect(fake.gains[0]).assertEqual(-0.04);
      expect(fake.appliedGains.length).assertEqual(1);
      expect(fake.appliedGains[0]).assertEqual(-0.04);
    });

    it('stops_ramp_when_guard_becomes_inactive', 0, async () => {
      const fake: FakeRampHost = new FakeRampHost();
      fake.stopAfterFirst = true;
      await runLoudnessGainRamp(0, -1.5, fake.build());
      expect(fake.gains.length).assertEqual(1);
      expect(fake.gains[0]).assertEqual(-0.5);
      expect(fake.appliedGains.length).assertEqual(1);
    });

    it('stops_after_gain_failure', 0, async () => {
      const fake: FakeRampHost = new FakeRampHost();
      fake.shouldReject = true;
      await runLoudnessGainRamp(0, -1.5, fake.build());
      expect(fake.gains.length).assertEqual(1);
      expect(fake.failures.length).assertEqual(1);
      expect(fake.failures[0]).assertEqual('boom');
      expect(fake.appliedGains.length).assertEqual(1);
      expect(fake.appliedGains[0]).assertEqual(-0.5);
    });
  });
}
