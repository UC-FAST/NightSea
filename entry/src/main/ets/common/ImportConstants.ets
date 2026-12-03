/** 导入前置步骤（后台任务/通知）的最长等待；超时后继续导入。 */
export const IMPORT_SETUP_TIMEOUT_MS: number = 2000;
/** 单文件复制与解析的最长等待。 */
export const IMPORT_FILE_TIMEOUT_MS: number = 120000;
/** 导入进度停滞多久视为异常。 */
export const IMPORT_STALL_TIMEOUT_MS: number = 60000;
/** 一次导入的硬超时。 */
export const IMPORT_HARD_TIMEOUT_MS: number = 180000;
/** 导入看门狗检查间隔。 */
export const IMPORT_WATCHDOG_INTERVAL_MS: number = 10000;
/** 一次性选择/导入允许的最大文件数。 */
export const IMPORT_MAX_FILES: number = 50;
/** 新导入是否直接引用源文件；关闭后恢复复制到沙箱。 */
export const DIRECT_SOURCE_IMPORT_ENABLED: boolean = true;
/** 外部分享导入在忙碌时的重试间隔与最大次数。 */
export const EXTERNAL_IMPORT_RETRY_INTERVAL_MS: number = 300;
export const EXTERNAL_IMPORT_MAX_RETRIES: number = 600;
/** 文件夹扫描保护：已有歌曲达到该数量且本次扫到不足 1/N 时放弃删除。 */
export const FOLDER_SCAN_PROTECT_MIN_EXISTING: number = 5;
export const FOLDER_SCAN_PROTECT_RATIO: number = 2;
