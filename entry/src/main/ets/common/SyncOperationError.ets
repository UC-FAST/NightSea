/** 云同步 SDK 调用失败：保留 BusinessError 的 code，同时满足 ArkTS 只能抛 Error 的限制。 */
export class SyncOperationError extends Error {
  code: number = 0;

  constructor(code: number, message: string) {
    super(message);
    this.name = 'SyncOperationError';
    this.code = code;
  }
}
