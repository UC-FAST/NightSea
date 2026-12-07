/**
 * 华为云空间端云同步的对外状态。
 * 当前仅服务层使用，后续设置页可直接绑定展示。
 */
export enum CloudSyncPhase {
  NOT_INITIALIZED = 0,
  IDLE = 1,
  NO_TABLES = 2,
  SYNCING = 3,
  SUCCESS = 4,
  FAILED = 5,
  STOPPED = 6
}

/** RDB cloudSync 返回码：成功、歌单可重试失败、云端同步被系统关闭、完成回调超时。 */
export const CLOUD_SYNC_CODE_SUCCESS: number = 0;
/** 1 = SDK ProgressCode.UNKNOWN_ERROR；歌单表失败时应用按冲突重试。 */
export const CLOUD_SYNC_CODE_PLAYLIST_RETRY: number = 1;
export const CLOUD_SYNC_CODE_DISABLED: number = 3;
export const CLOUD_SYNC_CODE_TIMEOUT: number = -2;

/** 以下数值与 relationalStore.ProgressCode 一致（API 10+）。 */
export const CLOUD_SYNC_CODE_NETWORK_ERROR: number = 2;
export const CLOUD_SYNC_CODE_LOCKED_BY_OTHERS: number = 4;
export const CLOUD_SYNC_CODE_RECORD_LIMIT_EXCEEDED: number = 5;
export const CLOUD_SYNC_CODE_NO_SPACE_FOR_ASSET: number = 6;
export const CLOUD_SYNC_CODE_BLOCKED_BY_NETWORK_STRATEGY: number = 7;

/** 单张同步表的结果，用于 Toast 展示“同步项目与内容”。 */
export class CloudSyncTableResult {
  table: string = '';
  total: number = 0;
  successful: number = 0;
  failed: number = 0;
  remained: number = 0;
}

/** 一次同步的可展示快照，避免外部直接修改服务内部状态。 */
export class CloudSyncSnapshot {
  phase: CloudSyncPhase = CloudSyncPhase.NOT_INITIALIZED;
  tables: string[] = [];
  tableResults: CloudSyncTableResult[] = [];
  total: number = 0;
  successful: number = 0;
  failed: number = 0;
  remained: number = 0;
  message: string = '';
  code: number = 0;
  lastSyncAt: number = 0;
}
