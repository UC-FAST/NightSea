import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x1200;
const TAG: string = 'NightSea';

export class Logger {
  static info(scope: string, message: string): void {
    hilog.info(DOMAIN, TAG, '[%{public}s] %{public}s', scope, message);
  }

  static warn(scope: string, message: string): void {
    hilog.warn(DOMAIN, TAG, '[%{public}s] %{public}s', scope, message);
  }

  static error(scope: string, message: string): void {
    hilog.error(DOMAIN, TAG, '[%{public}s] %{public}s', scope, message);
  }
}
