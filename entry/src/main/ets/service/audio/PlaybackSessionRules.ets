/** 播控会话/卡片/桌面歌词的纯判定规则（AVPlayer 状态字符串见 media.AVPlayerState）。 */

/** 桌面歌词可显示：正在播放/暂停，或冷启动展示歌曲的 idle 态。 */
export function isDesktopLyricShowable(hasSong: boolean, state: string, displaySong: boolean): boolean {
  if (!hasSong) {
    return false;
  }
  if (state === 'playing' || state === 'paused') {
    return true;
  }
  return state === 'idle' && displaySong;
}

/** 切歌加载期间 autoPlay 已排队，卡片保持播放态，避免 prepared 前先闪暂停。 */
export function isCardPlaying(state: string, autoPlay: boolean): boolean {
  if (state === 'playing') {
    return true;
  }
  return autoPlay &&
    (state === 'idle' || state === 'initialized' || state === 'prepared');
}

/** 卡片歌词节流延迟：立即推送为 0，否则补足距上次推送的最小间隔。 */
export function cardLyricDelay(immediate: boolean, elapsedMs: number, minIntervalMs: number): number {
  return immediate ? 0 : Math.max(0, minIntervalMs - elapsedMs);
}
