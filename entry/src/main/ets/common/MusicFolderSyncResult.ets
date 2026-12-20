/** 单个音乐文件夹的同步统计，供设置页汇总提示。 */
export class MusicFolderSyncResult {
  ok: boolean = true;
  keptEmpty: boolean = false;
  keptPartial: boolean = false;
  error: string = '';
  added: number = 0;
  removed: number = 0;
  updated: number = 0;
  skipped: number = 0;
  failed: number = 0;
  lyricsImported: number = 0;
  blocked: number = 0;

  /** 曲库内容是否发生变化（新增/移除/更新，更新含改名与移动）。 */
  hasLibraryChanges(): boolean {
    return this.added > 0 || this.removed > 0 || this.updated > 0;
  }

  merge(other: MusicFolderSyncResult): void {
    this.ok = this.ok && other.ok;
    this.keptEmpty = this.keptEmpty || other.keptEmpty;
    this.keptPartial = this.keptPartial || other.keptPartial;
    if (this.error.length === 0) {
      this.error = other.error;
    }
    this.added += other.added;
    this.removed += other.removed;
    this.updated += other.updated;
    this.skipped += other.skipped;
    this.failed += other.failed;
    this.lyricsImported += other.lyricsImported;
    this.blocked += other.blocked;
  }
}

/** 单文件夹同步的扫描快照：供"同步全部"在所有文件夹处理完后统一删除缺失歌曲。 */
export class MusicFolderSyncSnapshot {
  uri: string = '';
  /** 本次扫描到的路径键（含处理过程中新增/移动写入的路径）。 */
  scannedKeys: Set<string> = new Set<string>();
  /** 扫描成功且未被空结果/部分结果保护拦截，可用于删除。 */
  deletable: boolean = false;
}
