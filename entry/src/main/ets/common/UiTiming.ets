export const TOAST_SHORT_MS: number = 1500;
/** 定位失败 Toast 与悬浮定位按钮失败图标共用时长，必须保持同步。 */
export const LOCATE_FAIL_FEEDBACK_MS: number = TOAST_SHORT_MS;
export const TOAST_NORMAL_MS: number = 1800;
export const TOAST_DEFAULT_MS: number = 2000;
export const TOAST_LONG_MS: number = 2500;
export const TOAST_ERROR_MS: number = 3000;

/** 列表/详情页交互延迟。 */
export const LIST_LAYOUT_SETTLE_MS: number = 120;
export const DETAIL_SCROLL_DELAY_MS: number = 80;
/** 定位：远距离预跳转后等待一次布局（约两帧）再平滑居中。 */
export const LOCATE_SMOOTH_AFTER_JUMP_MS: number = 34;
export const INPUT_FOCUS_DELAY_MS: number = 80;
export const SHEET_INITIAL_SCROLL_DELAY_MS: number = 50;
export const LAYOUT_RESTORE_DELAY_MS: number = 50;

/** 下拉刷新指示器最短保持时长：确保 V2 批量刷新能观察到 true→false，
 *  刷新头才会回弹；builder 高度为 0，不会产生可见闪烁。 */
export const REFRESH_INDICATOR_MIN_MS: number = 50;

/** 歌词视口变化后的重居中延迟与封面刷新旋转帧间隔。 */
export const LYRIC_RECENTER_DELAY_MS: number = 80;
export const COVER_SPIN_FRAME_MS: number = 30;
