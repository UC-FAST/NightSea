export const NETWORK_RETRY_DELAY_MS: number = 1200;
export const TOAST_SHORT_MS: number = 1500;
/** 定位失败 Toast 与悬浮定位按钮失败图标共用时长，必须保持同步。 */
export const LOCATE_FAIL_FEEDBACK_MS: number = TOAST_SHORT_MS;
export const TOAST_NORMAL_MS: number = 1800;
export const TOAST_DEFAULT_MS: number = 2000;
export const TOAST_LONG_MS: number = 2500;
export const TOAST_ERROR_MS: number = 3000;

/** 云同步启动时应对 CLOUD_DISABLED 配置延迟的重试节奏。 */
export const CLOUD_SYNC_RETRY_DELAYS_MS: number[] = [0, 800, 2000];
/** 等待云同步 SYNC_FINISH 回调的最长时间。 */
export const SYNC_FINISH_TIMEOUT_MS: number = 5000;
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
/** 恢复播放进度时，距结尾不足该值则从头播放。 */
export const PROGRESS_RESTORE_GUARD_MS: number = 1000;

/** 顶部分类标签切换/重排相关延迟。 */
export const TAB_ANIMATION_DURATION_MS: number = 280;
/** NAS 标签出现/消失的推拉与淡入淡出时长。 */
export const NAS_TAB_ANIM_MS: number = 260;
export const TAB_RESTORE_DELAY_MS: number = 120;
export const TAB_REORDER_GUARD_MS: number = 360;
export const TAB_REORDER_IDLE_RESET_MS: number = 1200;
export const TAB_REORDER_CLICK_GUARD_MS: number = 300;
/** 相邻标签页预加载/数据预取：动画结束或 Tabs 就绪后的稳定延迟。 */
export const TAB_PREFETCH_SETTLE_MS: number = 120;
/** 列表输入变化后刷新相邻标签预取的防抖；需大于切换动画时长，避免在动画中重算。 */
export const TAB_PREFETCH_DEBOUNCE_MS: number = 400;

/** 列表/详情页交互延迟。 */
export const LIST_LAYOUT_SETTLE_MS: number = 120;
export const DETAIL_SCROLL_DELAY_MS: number = 80;
/** 定位：远距离预跳转后等待一次布局（约两帧）再平滑居中。 */
export const LOCATE_SMOOTH_AFTER_JUMP_MS: number = 34;
export const INPUT_FOCUS_DELAY_MS: number = 80;
export const SEARCH_FOCUS_DELAY_MS: number = 120;
export const SHEET_INITIAL_SCROLL_DELAY_MS: number = 50;
export const LAYOUT_RESTORE_DELAY_MS: number = 50;

/** 下拉刷新指示器最短保持时长：确保 V2 批量刷新能观察到 true→false，
 *  刷新头才会回弹；builder 高度为 0，不会产生可见闪烁。 */
export const REFRESH_INDICATOR_MIN_MS: number = 50;

/** 设置页强制上传的待命窗口（普通同步成功与强制上传失败共用 3 秒）。 */
export const FORCE_SYNC_ARM_MS: number = 3000;
/** 搜索输入防抖。 */
export const SEARCH_DEBOUNCE_MS: number = 150;
/** 云端音频面板静默刷新节流。 */
export const CLOUD_AUDIO_REFRESH_THROTTLE_MS: number = 300;
/** 歌词视口变化后的重居中延迟与封面刷新旋转帧间隔。 */
export const LYRIC_RECENTER_DELAY_MS: number = 80;
export const COVER_SPIN_FRAME_MS: number = 30;
/** 回前台/冷启动自动同步音乐文件夹的启动延迟：让首帧先完成。 */
export const AUTO_FOLDER_SYNC_START_DELAY_MS: number = 1000;
/** 自动同步音乐文件夹的最小触发间隔，避免频繁切换前后台反复扫描。 */
export const AUTO_FOLDER_SYNC_MIN_INTERVAL_MS: number = 15000;
