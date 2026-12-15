export interface TimerScheduler {
  setTimeout(handler: () => void, delayMs: number): number;
  clearTimeout(id: number): void;
}

export class SystemTimerScheduler implements TimerScheduler {
  setTimeout(handler: () => void, delayMs: number): number {
    return setTimeout(handler, delayMs);
  }

  clearTimeout(id: number): void {
    clearTimeout(id);
  }
}

export const systemTimerScheduler: TimerScheduler = new SystemTimerScheduler();
