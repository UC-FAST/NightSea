import { BusinessError } from '@kit.BasicServicesKit';
import { delay } from '../../common/Delay';
import { loudnessRampStepMs, loudnessRampSteps } from './AudioLoudnessMath';

export interface LoudnessRampHost {
  isActive: () => boolean;
  applyGain: (gainDb: number) => Promise<void>;
  onGainApplied: (gainDb: number) => void;
  onGainFailed: (message: string) => void;
}

function invokeGain(host: LoudnessRampHost, gainDb: number, onFailed: () => void): void {
  try {
    host.applyGain(gainDb).catch((err: BusinessError): void => {
      onFailed();
      host.onGainFailed(err.message);
    });
  } catch (err) {
    onFailed();
    host.onGainFailed((err as BusinessError).message);
  }
}

export async function runLoudnessGainRamp(start: number, target: number, host: LoudnessRampHost): Promise<void> {
  let failed: boolean = false;
  const markFailed: () => void = (): void => {
    failed = true;
  };
  const delta: number = Math.abs(target - start);
  if (delta < 0.05) {
    if (!host.isActive()) {
      return;
    }
    invokeGain(host, target, markFailed);
    if (!failed) {
      host.onGainApplied(target);
    }
    return;
  }
  const steps: number = loudnessRampSteps(delta);
  const stepMs: number = loudnessRampStepMs(delta, steps);
  for (let i = 1; i <= steps; i++) {
    if (failed || !host.isActive()) {
      return;
    }
    const value: number = start + (target - start) * i / steps;
    invokeGain(host, value, markFailed);
    if (!failed) {
      host.onGainApplied(value);
    }
    if (i < steps) {
      await delay(stepMs);
    }
  }
}
