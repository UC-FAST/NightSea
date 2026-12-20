import { LyricsCacheStore, LyricsSourceEntry } from './LyricsCacheStore';
import { LyricsCacheAccess } from './LyricsCacheAccess';
import { LyricsSource } from './LyricsSource';

/** 歌词缓存访问实现：store 在 LibraryStorageService.init 后才创建，统一经 provider 解析。 */
export class LyricsCacheAccessImpl implements LyricsCacheAccess {
  private getStore: () => LyricsCacheStore | undefined;

  constructor(getStore: () => LyricsCacheStore | undefined) {
    this.getStore = getStore;
  }

  loadLyrics(id: string): string {
    const store: LyricsCacheStore | undefined = this.getStore();
    return store !== undefined ? store.loadLyrics(id) : '';
  }

  saveLyrics(id: string, content: string, sourceType: string = '', sourceDetail: string = ''): boolean {
    const store: LyricsCacheStore | undefined = this.getStore();
    return store !== undefined ? store.saveLyrics(id, content, sourceType, sourceDetail) : false;
  }

  saveLyricsFromCloud(id: string, content: string, sourceType: string = '',
    sourceDetail: string = '', updatedAt: number = 0): boolean {
    const store: LyricsCacheStore | undefined = this.getStore();
    return store !== undefined
      ? store.saveLyricsFromCloud(id, content, sourceType, sourceDetail, updatedAt) : false;
  }

  getLyricsUpdatedAt(id: string): number {
    const store: LyricsCacheStore | undefined = this.getStore();
    return store !== undefined ? store.getUpdatedAt(id) : 0;
  }

  touchLyricsUpdatedAt(id: string, updatedAt: number): void {
    const store: LyricsCacheStore | undefined = this.getStore();
    if (store !== undefined) {
      store.touchUpdatedAt(id, updatedAt);
    }
  }

  getLyricsClearedAt(id: string): number {
    const store: LyricsCacheStore | undefined = this.getStore();
    return store !== undefined ? store.getClearedAt(id) : 0;
  }

  hasCachedLyrics(id: string): boolean {
    const store: LyricsCacheStore | undefined = this.getStore();
    return store !== undefined ? store.hasCached(id) : false;
  }

  deleteLyrics(id: string): void {
    const store: LyricsCacheStore | undefined = this.getStore();
    if (store !== undefined) {
      store.deleteForSong(id);
    }
  }

  hasLyrics(id: string): boolean {
    const store: LyricsCacheStore | undefined = this.getStore();
    return store !== undefined ? store.hasLyrics(id) : false;
  }

  markLyricsMissed(id: string): void {
    const store: LyricsCacheStore | undefined = this.getStore();
    if (store !== undefined) {
      store.markMissed(id);
    }
  }

  isLyricsMissed(id: string): boolean {
    const store: LyricsCacheStore | undefined = this.getStore();
    return store !== undefined ? store.isMissed(id) : false;
  }

  markLyricsUserCleared(id: string): void {
    this.markLyricsUserClearedAt(id, Date.now());
  }

  markLyricsUserClearedAt(id: string, at: number): void {
    const store: LyricsCacheStore | undefined = this.getStore();
    if (store !== undefined) {
      store.markUserClearedAt(id, at);
    }
  }

  clearLyricsUserCleared(id: string): void {
    const store: LyricsCacheStore | undefined = this.getStore();
    if (store !== undefined) {
      store.clearUserCleared(id);
    }
  }

  isLyricsUserCleared(id: string): boolean {
    const store: LyricsCacheStore | undefined = this.getStore();
    return store !== undefined ? store.isUserCleared(id) : false;
  }

  getLyricsSource(id: string): LyricsSource {
    const store: LyricsCacheStore | undefined = this.getStore();
    const entry: LyricsSourceEntry | undefined = store !== undefined ? store.getSource(id) : undefined;
    return entry !== undefined ? new LyricsSource(entry.type, entry.detail) : new LyricsSource();
  }

  getLyricsSourcePreference(songKey: string): string {
    const store: LyricsCacheStore | undefined = this.getStore();
    return store !== undefined ? store.getSourcePreference(songKey) : '';
  }

  setLyricsSourcePreference(songKey: string, source: string): boolean {
    const store: LyricsCacheStore | undefined = this.getStore();
    return store !== undefined ? store.setSourcePreference(songKey, source) : false;
  }

  getLyricsCacheSize(): number {
    const store: LyricsCacheStore | undefined = this.getStore();
    return store !== undefined ? store.getCacheSize() : 0;
  }

  clearLyrics(): number {
    const store: LyricsCacheStore | undefined = this.getStore();
    return store !== undefined ? store.clearAll() : 0;
  }
}
