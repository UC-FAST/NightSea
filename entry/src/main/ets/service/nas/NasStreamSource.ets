/** 远端音频流地址与请求头；仅在内存中使用，不持久化。 */
export class NasStreamSource {
  url: string = '';
  headers: Record<string, string> = {};
  allowSelfSigned: boolean = false;
  /** 仅 SMB 本机 HTTP 桥接源使用：释放 token 并关闭对应 SMB 会话。 */
  releaseStream: (() => void) | undefined = undefined;
  /** 仅 SMB 源使用：按闭区间 [start, end] 直接读取远端文件片段。 */
  readRange: ((start: number, end: number) => Promise<ArrayBuffer | undefined>) | undefined = undefined;
}
