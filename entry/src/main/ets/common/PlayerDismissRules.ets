/** 播放页下滑关闭：手势启动距离（vp）。 */
export const PLAYER_DISMISS_SWIPE_START_DISTANCE_VP: number = 24;
/** 播放页下滑关闭：松手关闭位移阈值（vp）。 */
export const PLAYER_DISMISS_SWIPE_CLOSE_DISTANCE_VP: number = 64;
/** 播放页下滑关闭：松手关闭速度阈值（vp/s）。 */
export const PLAYER_DISMISS_SWIPE_CLOSE_VELOCITY_VP_S: number = 1000;

/** 播放页下滑关闭判定：向下位移 >= 64vp 或向下速度 >= 1000vp/s。 */
export function resolvePlayerDismissSwipe(offsetY: number, velocityY: number): boolean {
  const validOffset: number = Number.isFinite(offsetY) ? offsetY : 0;
  const validVelocity: number = Number.isFinite(velocityY) ? velocityY : 0;
  return validOffset >= PLAYER_DISMISS_SWIPE_CLOSE_DISTANCE_VP ||
    validVelocity >= PLAYER_DISMISS_SWIPE_CLOSE_VELOCITY_VP_S;
}
