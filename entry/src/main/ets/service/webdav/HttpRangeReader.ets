import { http } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import {
  exceedsRangeLimit, isRangeStatusAccepted, rangeLength
} from './RangeReadPolicy';

const RANGE_CONNECT_TIMEOUT_MS: number = 10000;
const RANGE_READ_TIMEOUT_MS: number = 15000;
const RANGE_TOTAL_TIMEOUT_MS: number = 20000;
const MAX_RANGE_BYTES: number = 16 * 1024 * 1024;

function concatChunks(chunks: ArrayBuffer[], length: number): ArrayBuffer {
  const output: Uint8Array = new Uint8Array(length);
  let offset: number = 0;
  for (let i = 0; i < chunks.length; i++) {
    output.set(new Uint8Array(chunks[i]), offset);
    offset += chunks[i].byteLength;
  }
  return output.buffer;
}

/** 通过 HTTP Range 读取远端文件片段；流式接收并限制总长度，服务器忽略 Range 时安全放弃。 */
export class HttpRangeReader {
  static async read(url: string, headers: Record<string, string>, allowSelfSigned: boolean,
    start: number, end: number): Promise<ArrayBuffer | undefined> {
    const expected: number = rangeLength(start, end);
    if (url.length === 0 || start < 0 || expected <= 0) {
      return undefined;
    }
    if (expected > MAX_RANGE_BYTES) {
      Logger.warn('WebDav', `range request too large: ${expected}`);
      return undefined;
    }

    const request: http.HttpRequest = http.createHttp();
    let settled: boolean = false;
    let status: number = 0;
    let received: number = 0;
    let dataEnded: boolean = false;
    let timerId: number = -1;
    const chunks: ArrayBuffer[] = [];
    let resolveResult: ((value: ArrayBuffer | undefined) => void) | undefined = undefined;
    const result: Promise<ArrayBuffer | undefined> =
      new Promise<ArrayBuffer | undefined>((resolve: (value: ArrayBuffer | undefined) => void) => {
        resolveResult = resolve;
      });

    const finish = (value: ArrayBuffer | undefined): void => {
      if (settled) {
        return;
      }
      settled = true;
      if (timerId >= 0) {
        clearTimeout(timerId);
        timerId = -1;
      }
      if (resolveResult !== undefined) {
        resolveResult(value);
      }
    };

    const abort = (message: string): void => {
      if (settled) {
        return;
      }
      Logger.warn('WebDav', message);
      finish(undefined);
      try {
        request.destroy();
      } catch (err) { // silent-ok: 中止 Range 请求失败不影响返回值
      }
    };

    const completeIfReady = (): void => {
      if (settled || !dataEnded || status === 0) {
        return;
      }
      if (!isRangeStatusAccepted(status, start) || received <= 0) {
        finish(undefined);
        return;
      }
      finish(concatChunks(chunks, received));
    };

    request.on('dataReceive', (data: ArrayBuffer) => {
      if (settled) {
        return;
      }
      if (status !== 0 && !isRangeStatusAccepted(status, start)) {
        abort(`range stream rejected http=${status} start=${start}`);
        return;
      }
      if (exceedsRangeLimit(received, data.byteLength, expected)) {
        abort(`range stream exceeded expected=${expected} start=${start}`);
        return;
      }
      chunks.push(data);
      received += data.byteLength;
    });
    request.on('dataEnd', () => {
      if (settled) {
        return;
      }
      dataEnded = true;
      completeIfReady();
    });

    timerId = setTimeout(() => {
      abort(`range stream timeout start=${start}`);
    }, RANGE_TOTAL_TIMEOUT_MS);

    try {
      const rangeHeaders: Record<string, string> = {};
      const keys: string[] = Object.keys(headers);
      for (let i = 0; i < keys.length; i++) {
        rangeHeaders[keys[i]] = headers[keys[i]];
      }
      rangeHeaders['Range'] = `bytes=${start}-${end}`;
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        header: rangeHeaders,
        connectTimeout: RANGE_CONNECT_TIMEOUT_MS,
        readTimeout: RANGE_READ_TIMEOUT_MS,
        maxLimit: expected,
        usingCache: false
      };
      if (allowSelfSigned) {
        options.remoteValidation = 'skip';
      }
      request.requestInStream(url, options).then((code: number) => {
        status = code;
        if (!isRangeStatusAccepted(code, start)) {
          abort(`range stream rejected http=${code} start=${start}`);
          return;
        }
        completeIfReady();
      }).catch((err: BusinessError) => {
        if (!settled) {
          Logger.warn('WebDav', `range stream failed start=${start}: ${err.message}`);
        }
        finish(undefined);
      });
      return await result;
    } catch (err) {
      Logger.warn('WebDav', `range stream failed start=${start}: ${(err as BusinessError).message}`);
      finish(undefined);
      return undefined;
    } finally {
      if (timerId >= 0) {
        clearTimeout(timerId);
        timerId = -1;
      }
      try {
        request.off('dataReceive');
        request.off('dataEnd');
      } catch (err) { // silent-ok: 解绑 Range 流监听失败不影响结果
      }
      request.destroy();
      if (!settled) {
        finish(undefined);
      }
    }
  }
}
