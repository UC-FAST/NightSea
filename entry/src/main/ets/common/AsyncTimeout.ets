import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from './Logger';

/** 判断是否为 withTimeout 产生的超时错误（底层任务可能仍在继续）。 */
export function isTimeoutError(error: Error): boolean {
  return error.name === 'TimeoutError';
}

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
      const timeoutError: Error = new Error(`${label} timeout`);
      timeoutError.name = 'TimeoutError';
      reject(timeoutError);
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
