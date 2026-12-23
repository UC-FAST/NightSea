/** 云同步启动时应对 CLOUD_DISABLED 配置延迟的重试节奏。 */
export const CLOUD_SYNC_RETRY_DELAYS_MS: number[] = [0, 800, 2000];
/** 等待云同步 SYNC_FINISH 回调的最长空闲时间；Promise 落定后至少再等一个完整窗口。 */
export const SYNC_FINISH_TIMEOUT_MS: number = 15000;
/** 关闭云同步后等待底层同步停止的时间。 */
export const SYNC_DISABLE_WAIT_MS: number = 5000;
/** 同步空闲判定后的稳定窗口与轮询间隔。 */
export const SYNC_IDLE_SETTLE_MS: number = 150;
export const SYNC_IDLE_POLL_MS: number = 100;
/** 歌单同步完成后等待空闲的时间。 */
export const PLAYLIST_SYNC_WAIT_MS: number = 8000;
/** 删除歌曲后等待 songmeta/songfiles 等云表同步完成的时间。 */
export const SONG_DELETE_SYNC_WAIT_MS: number = 8000;
/** 云端变更自动拉取的节流与防抖。 */
export const CLOUD_AUTO_PULL_THROTTLE_MS: number = 1500;
export const CLOUD_CHANGE_DEBOUNCE_MS: number = 600;
/** 抑制窗口尾随拉取的最小间隔，避免本地连续同步触发过多云拉取。 */
export const CLOUD_SUPPRESS_TRAILING_COOLDOWN_MS: number = 10000;
/** App 回到前台时，距上次成功同步/上次尝试超过该时长才静默补拉。 */
export const FOREGROUND_CLOUD_SYNC_MIN_MS: number = 15000;
/** 云同步结束后等待系统自动同步/并发拉取落库，再做一次媒体修订号复查。 */
export const CLOUD_MEDIA_SETTLE_MS: number = 1500;
/** 通知栏进度更新的最小间隔。 */
export const NOTIFICATION_PROGRESS_INTERVAL_MS: number = 200;
/** 云同步/上传队列的请求合并窗口。 */
export const CLOUD_SYNC_DEBOUNCE_MS: number = 300;
/** 设置页强制上传的待命窗口（普通同步成功与强制上传失败共用 3 秒）。 */
export const FORCE_SYNC_ARM_MS: number = 3000;
/** 云端音频面板静默刷新节流。 */
export const CLOUD_AUDIO_REFRESH_THROTTLE_MS: number = 300;
