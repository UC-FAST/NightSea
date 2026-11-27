import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from './Logger';

/** 单个异步步骤的最长等待，超时后继续后续流程。 */
export function withTimeout<T>(task: Promise<T>, ms: number, label: string): Promise<T> {
  return new Promise<T>((resolve: (value: T) => void, reject: (reason: Error) => void) => {
    let settled: boolean = false;
    const timer: number = setTimeout(() => {
      if (settled) {
        return;
      }
      settled = true;
      Logger.warn('Import', `${label} timeout after ${ms}ms`);
      reject(new Error(`${label} timeout`));
    }, ms);
    task.then((value: T) => {
      if (settled) {
        return;
      }
      settled = true;
      clearTimeout(timer);
      resolve(value);
    }).catch((err: BusinessError) => {
      if (settled) {
        return;
      }
      settled = true;
      clearTimeout(timer);
      reject(new Error(err.message));
    });
  });
}
