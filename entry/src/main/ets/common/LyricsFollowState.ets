/**
 * 歌词自动跟随纯状态（无 UI/定时器依赖）。
 * 规则：
 * - 只有手指按在歌词列表上时开始的滚动才算用户接管；程序化滚动（含不可见页延迟启动、
 *   动画被打断）不会改写 userScrolling，避免自动跟随被永久锁死；
 * - 页面不可见时不跟随；由不可见变为可见时 setActive 返回 true，由调用方安排重新居中。
 */
export class LyricsFollowState {
  private active: boolean;
  private userScrolling: boolean = false;
  private touching: boolean = false;

  constructor(active: boolean = false) {
    this.active = active;
  }

  isActive(): boolean {
    return this.active;
  }

  isUserScrolling(): boolean {
    return this.userScrolling;
  }

  /** 允许自动跟随：页面可见且未被用户接管。 */
  canFollow(): boolean {
    return this.active && !this.userScrolling;
  }

  /** 可见性变化：返回是否由不可见变为可见（需要重新居中）；激活/离开都会清空 touching 与 userScrolling。 */
  setActive(active: boolean): boolean {
    const becameActive: boolean = active && !this.active;
    this.active = active;
    this.touching = false;
    this.userScrolling = false;
    return becameActive;
  }

  /** 手指按下列表：立即由用户接管（仅页面可见时生效）。 */
  touchDown(): void {
    if (!this.active) {
      return;
    }
    this.touching = true;
    this.userScrolling = true;
  }

  /** 手指抬起/取消：清 touching；返回是否需要启动“松手后恢复跟随”定时器。 */
  touchUp(): boolean {
    this.touching = false;
    return this.active && this.userScrolling;
  }

  /** 滚动开始：仅手指仍在列表上时才算用户接管并返回 true（需取消恢复定时器）；程序化滚动返回 false。 */
  scrollStart(): boolean {
    if (!this.active || !this.touching) {
      return false;
    }
    this.userScrolling = true;
    return true;
  }

  /** 滚动停止：仍处于用户接管态时需要启动恢复定时器。 */
  scrollStop(): boolean {
    return this.active && this.userScrolling;
  }

  /** 恢复自动跟随但不动 touching（播放/暂停、点击歌词行）。 */
  resumeFollow(): void {
    this.userScrolling = false;
  }

  /** 彻底复位：userScrolling=false、touching=false（切歌、歌词重载、重建、回前台、可见性切换）。 */
  reset(): void {
    this.userScrolling = false;
    this.touching = false;
  }
}
