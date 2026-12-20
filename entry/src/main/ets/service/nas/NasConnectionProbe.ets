import { NasConnection, NasError, NasErrorKind } from '../../model/NasConnection';
import { NasClient } from './NasClient';

/** NAS 接续目标端连接预检结果。 */
export enum NasProbeOutcome {
  OK = 0,
  AUTH = 1,
  UNAVAILABLE = 2
}

/** 认证类错误单独归类用于引导补充密码；其余统一按不可用处理。 */
export function nasProbeOutcomeForError(error: Object): NasProbeOutcome {
  if (error instanceof NasError && error.kind === NasErrorKind.AUTH) {
    return NasProbeOutcome.AUTH;
  }
  return NasProbeOutcome.UNAVAILABLE;
}

/** 三协议通用连接预检（WebDAV/SMB/DLNA 的 connect）；只返回结果，不抛出。 */
export async function probeNasConnection(connection: NasConnection,
  password: string): Promise<NasProbeOutcome> {
  const client: NasClient = new NasClient(connection, password);
  try {
    await client.connect();
    return NasProbeOutcome.OK;
  } catch (err) {
    return nasProbeOutcomeForError(err as Object);
  } finally {
    client.close();
  }
}
