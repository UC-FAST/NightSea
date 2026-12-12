const ONLINE_LYRICS_CAPACITY: number = 32;

/**
 * NAS 在线歌曲歌词的会话内缓存。
 * 只保存在内存，不写歌词文件或云端；重启 App 后自然清空。
 */
export class OnlineLyricsMemory {
  private contents: Map<string, string> = new Map<string, string>();
  private sources: Map<string, string> = new Map<string, string>();
  private misses: Set<string> = new Set<string>();
  private order: string[] = [];

  has(songId: string): boolean {
    return this.contents.has(songId);
  }

  get(songId: string): string {
    return this.contents.get(songId) ?? '';
  }

  getSource(songId: string): string {
    return this.sources.get(songId) ?? '';
  }

  remember(songId: string, content: string, source: string = ''): void {
    if (songId.length === 0 || content.length === 0) {
      return;
    }
    if (this.contents.has(songId)) {
      const index: number = this.order.indexOf(songId);
      if (index >= 0) {
        this.order.splice(index, 1);
      }
    } else if (this.order.length >= ONLINE_LYRICS_CAPACITY) {
      const oldest: string | undefined = this.order.shift();
      if (oldest !== undefined) {
        this.contents.delete(oldest);
        this.sources.delete(oldest);
        this.misses.delete(oldest);
      }
    }
    this.contents.set(songId, content);
    this.sources.set(songId, source);
    this.misses.delete(songId);
    this.order.push(songId);
  }

  forget(songId: string): void {
    this.contents.delete(songId);
    this.sources.delete(songId);
    const index: number = this.order.indexOf(songId);
    if (index >= 0) {
      this.order.splice(index, 1);
    }
  }

  isMiss(songId: string): boolean {
    return this.misses.has(songId);
  }

  markMiss(songId: string): void {
    if (songId.length > 0) {
      this.misses.add(songId);
    }
  }

  clearMiss(songId: string): void {
    this.misses.delete(songId);
  }

  clear(): void {
    this.contents.clear();
    this.sources.clear();
    this.misses.clear();
    this.order = [];
  }
}
