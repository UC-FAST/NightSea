const NAS_UPLOAD_COMPLETED_CHECK_MS: number = 1200;

/**
 * NAS 上传进度的全局可观察状态：歌曲列表封面据此显示排队、进度环与完成勾选。
 * 数组字段更新一律整体替换，触发 V2 观察；完成反馈定时器在 clear 或新批次时统一清理。
 */
@ObservedV2
export class NasUploadProgressState {
  private static instance: NasUploadProgressState | undefined = undefined;

  static getInstance(): NasUploadProgressState {
    if (NasUploadProgressState.instance === undefined) {
      NasUploadProgressState.instance = new NasUploadProgressState();
    }
    return NasUploadProgressState.instance;
  }

  @Trace currentSongId: string = '';
  /** 当前上传歌曲进度 0..1；-1 表示无正在上传的歌曲。 */
  @Trace currentProgress: number = -1;
  /** 本批次尚未开始上传的歌曲 id。 */
  @Trace queuedSongIds: string[] = [];
  /** 已上传完成、短暂显示满环 + check 的歌曲 id。 */
  @Trace completedSongIds: string[] = [];
  private completedTimers: Map<string, number> = new Map<string, number>();

  private clearCompletedTimers(): void {
    this.completedTimers.forEach((timer: number) => {
      clearTimeout(timer);
    });
    this.completedTimers.clear();
  }

  beginBatch(songIds: string[]): void {
    this.clearCompletedTimers();
    this.currentSongId = '';
    this.currentProgress = -1;
    this.queuedSongIds = songIds.slice();
    this.completedSongIds = [];
  }

  startSong(songId: string): void {
    this.currentSongId = songId;
    this.currentProgress = 0;
    if (this.queuedSongIds.indexOf(songId) >= 0) {
      this.queuedSongIds = this.queuedSongIds.filter((id: string): boolean => id !== songId);
    }
  }

  updateProgress(ratio: number): void {
    if (this.currentSongId.length === 0) {
      return;
    }
    this.currentProgress = Math.max(0, Math.min(1, ratio));
  }

  finishSong(songId: string, succeeded: boolean): void {
    if (this.currentSongId === songId) {
      this.currentSongId = '';
      this.currentProgress = -1;
    }
    if (!succeeded) {
      return;
    }
    const next: string[] = this.completedSongIds.slice();
    if (next.indexOf(songId) < 0) {
      next.push(songId);
    }
    this.completedSongIds = next;
    const existing: number | undefined = this.completedTimers.get(songId);
    if (existing !== undefined) {
      clearTimeout(existing);
    }
    const timer: number = setTimeout(() => {
      this.completedTimers.delete(songId);
      const index: number = this.completedSongIds.indexOf(songId);
      if (index >= 0) {
        const remaining: string[] = this.completedSongIds.slice();
        remaining.splice(index, 1);
        this.completedSongIds = remaining;
      }
    }, NAS_UPLOAD_COMPLETED_CHECK_MS);
    this.completedTimers.set(songId, timer);
  }

  finishBatch(): void {
    this.currentSongId = '';
    this.currentProgress = -1;
    this.queuedSongIds = [];
  }

  clear(): void {
    this.clearCompletedTimers();
    this.currentSongId = '';
    this.currentProgress = -1;
    this.queuedSongIds = [];
    this.completedSongIds = [];
  }

  uploadProgressForSong(songId: string): number {
    return this.currentSongId === songId ? Math.max(0, this.currentProgress) : -1;
  }

  isSongQueued(songId: string): boolean {
    return this.queuedSongIds.indexOf(songId) >= 0;
  }

  isSongCompleted(songId: string): boolean {
    return this.completedSongIds.indexOf(songId) >= 0;
  }

  /** 歌曲是否属于当前上传批次且尚未完成（当前上传或排队中）。 */
  isSongUploadActive(songId: string): boolean {
    return this.currentSongId === songId || this.queuedSongIds.indexOf(songId) >= 0;
  }
}

export const nasUploadProgressState: NasUploadProgressState = NasUploadProgressState.getInstance();
