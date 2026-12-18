import { rcp } from '@kit.RemoteCommunicationKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { delay } from '../../common/Delay';
import { Logger } from '../../common/Logger';
import { WebDavConnection } from '../../model/WebDavConnection';
import {
  CLEANUP_CONFIRM_DELAY_MS,
  cleanupDeleteDelayMs,
  cleanupDeleteOutcome,
  MAX_CLEANUP_DELETE_ATTEMPTS,
  WebDavCleanupOutcome
} from './WebDavUploadCleanupRules';

const CLEANUP_CONNECT_TIMEOUT_MS: number = 5000;
const CLEANUP_TRANSFER_TIMEOUT_MS: number = 10000;
const CLEANUP_INACTIVITY_TIMEOUT_MS: number = 10000;

interface CleanupDeleteAttempt {
  outcome: WebDavCleanupOutcome;
  status: number;
}

async function deleteOnce(connection: WebDavConnection, baseAuth: string,
  url: string): Promise<CleanupDeleteAttempt> {
  let session: rcp.Session | undefined = undefined;
  try {
    session = rcp.createSession();
    const headers: rcp.RequestHeaders = baseAuth.length > 0
      ? { 'authorization': baseAuth }
      : {};
    const request: rcp.Request = new rcp.Request(url, 'DELETE', headers);
    const transfer: rcp.TransferConfiguration = {
      autoRedirect: false,
      timeout: {
        connectMs: CLEANUP_CONNECT_TIMEOUT_MS,
        transferMs: CLEANUP_TRANSFER_TIMEOUT_MS,
        inactivityMs: CLEANUP_INACTIVITY_TIMEOUT_MS
      }
    };
    const security: rcp.SecurityConfiguration = {
      remoteValidation: connection.allowSelfSigned ? 'skip' : 'system'
    };
    const configuration: rcp.Configuration = {
      transfer,
      security
    };
    request.configuration = configuration;
    const response: rcp.Response = await session.fetch(request);
    const result: CleanupDeleteAttempt = {
      outcome: cleanupDeleteOutcome(response.statusCode),
      status: response.statusCode
    };
    return result;
  } catch (err) {
    const result: CleanupDeleteAttempt = {
      outcome: WebDavCleanupOutcome.RETRY,
      status: 0
    };
    return result;
  } finally {
    if (session !== undefined) {
      try {
        session.close();
      } catch (err) { // silent-ok: 清理 session 关闭失败不影响清理结果
      }
    }
  }
}

async function runDeleteCleanup(connection: WebDavConnection, baseAuth: string, url: string,
  tag: string): Promise<void> {
  let attempts: number = 0;
  let confirming: boolean = false;
  let lastStatus: number = 0;
  while (attempts < MAX_CLEANUP_DELETE_ATTEMPTS) {
    await delay(confirming ? CLEANUP_CONFIRM_DELAY_MS : cleanupDeleteDelayMs(attempts));
    const result: CleanupDeleteAttempt = await deleteOnce(connection, baseAuth, url);
    lastStatus = result.status;
    if (result.outcome === WebDavCleanupOutcome.STOP) {
      Logger.warn('WebDav', `cleanup delete stopped status=${lastStatus} (${tag})`);
      return;
    }
    if (result.outcome === WebDavCleanupOutcome.RETRY) {
      confirming = false;
      attempts++;
      continue;
    }
    if (confirming) {
      return;
    }
    confirming = true;
  }
  Logger.warn('WebDav', `cleanup delete exhausted status=${lastStatus} (${tag})`);
}

/** 异步 best-effort DELETE 远端文件：不阻塞调用方，延迟重试并做一次确认删除，失败仅记录日志。 */
export function scheduleWebDavDeleteUrl(connection: WebDavConnection, baseAuth: string, url: string,
  tag: string): void {
  if (url.length === 0) {
    return;
  }
  runDeleteCleanup(connection, baseAuth, url, tag).catch((err: BusinessError): void => {
    Logger.warn('WebDav', `cleanup delete failed (${tag}): ${err.message}`);
  });
}
