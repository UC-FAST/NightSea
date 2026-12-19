const SLIDE_DIRECTION_PENDING_MS: number = 1000;

/** 封面切歌推拉方向状态：迷你播放器与播放页共享封面共用。 */
@ObservedV2
export class CoverSlideState {
  private static instance: CoverSlideState | undefined = undefined;

  static getInstance(): CoverSlideState {
    if (CoverSlideState.instance === undefined) {
      CoverSlideState.instance = new CoverSlideState();
    }
    return CoverSlideState.instance;
  }

  /** >= 0 下一首（旧图左出、新图右入）；< 0 上一首（反向）。 */
  @Trace direction: number = 1;
  private pendingDirection: number = 0;
  private pendingTimer: number = -1;
  private lastSongId: string = '';

  /** 显式切歌操作（按钮/手势）先登记方向，等待歌曲实际切换时消费。 */
  arm(direction: number): void {
    const normalized: number = direction < 0 ? -1 : 1;
    if (this.pendingTimer >= 0) {
      clearTimeout(this.pendingTimer);
    }
    this.pendingDirection = normalized;
    this.direction = normalized;
    this.pendingTimer = setTimeout(() => {
      this.pendingTimer = -1;
      this.pendingDirection = 0;
    }, SLIDE_DIRECTION_PENDING_MS);
  }

  /** 记录初始/当前歌曲身份，供下一次切歌推断外部方向。 */
  syncCurrentSong(songId: string): void {
    this.lastSongId = songId;
  }

  /** 当前歌曲身份变化后更新方向：显式 pending 优先，否则按新旧曲相邻关系推断。 */
  onSongChanged(newSongId: string, previousSongId: string, nextSongId: string): void {
    const oldId: string = this.lastSongId;
    this.lastSongId = newSongId;
    if (oldId.length === 0 || newSongId.length === 0 || oldId === newSongId) {
      this.clearPending();
      return;
    }
    const pending: number = this.pendingDirection;
    this.clearPending();
    if (pending !== 0) {
      this.direction = pending;
      return;
    }
    if (previousSongId === oldId) {
      this.direction = 1;
      return;
    }
    if (nextSongId === oldId) {
      this.direction = -1;
      return;
    }
    this.direction = 1;
  }

  private clearPending(): void {
    if (this.pendingTimer >= 0) {
      clearTimeout(this.pendingTimer);
      this.pendingTimer = -1;
    }
    this.pendingDirection = 0;
  }
}

export const coverSlideState: CoverSlideState = CoverSlideState.getInstance();
