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

  reset(): void {
    this.phase = CloudSyncPhase.NOT_INITIALIZED;
    this.tables = [];
    this.tableResults = [];
    this.total = 0;
    this.successful = 0;
    this.failed = 0;
    this.remained = 0;
    this.message = '';
    this.code = 0;
    this.lastSyncAt = 0;
  }
}
