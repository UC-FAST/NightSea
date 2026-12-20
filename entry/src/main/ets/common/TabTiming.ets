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
