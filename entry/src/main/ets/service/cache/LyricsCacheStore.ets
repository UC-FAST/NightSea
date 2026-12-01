import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { LyricsSourcePreference } from '../../model/LyricsSourcePreference';
import { PreferencesStore } from './PreferencesStore';

class LyricsCacheEntry {
  id: string = '';
  size: number = 0;
  sourceType: string = '';
  sourceDetail: string = '';
}

/** 歌词来源结果；由 CacheService 转换为对外的 LyricsSource。 */
export class LyricsSourceEntry {
  type: string = '';
  detail: string = '';

  constructor(type: string = '', detail: string = '') {
    this.type = type;
    this.detail = detail;
  }
}

/** 歌词缓存：文件、索引、暂无歌词标记与单曲来源偏好。 */
export class LyricsCacheStore {
  private prefs: PreferencesStore;
  private lyricsDir: string;
  private misses: Set<string> = new Set<string>();
  private userCleared: Set<string> = new Set<string>();
  private sourcePrefs: Map<string, LyricsSourcePreference> | undefined = undefined;
  private ids: Set<string> = new Set<string>();

  constructor(prefs: PreferencesStore, lyricsDir: string) {
    this.prefs = prefs;
    this.lyricsDir = lyricsDir;
  }

  /** 启动时加载索引与未命中集合。 */
  load(): void {
    this.loadIds();
    this.loadMisses();
    this.loadUserCleared();
  }

  private path(id: string): string {
    return `${this.lyricsDir}/${id}.lrc`;
  }

  loadLyrics(id: string): string {
    const path: string = this.path(id);
    try {
      if (!fileIo.accessSync(path)) {
        return '';
      }
      return fileIo.readTextSync(path);
    } catch (err) {
      Logger.warn('Cache', `read lyrics failed: ${(err as BusinessError).message}`);
      return '';
    }
  }

  saveLyrics(id: string, content: string, sourceType: string = '', sourceDetail: string = ''): boolean {
    const path: string = this.path(id);
    try {
      const file = fileIo.openSync(path,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      try {
        fileIo.writeSync(file.fd, content);
      } finally {
        fileIo.closeSync(file);
      }
      this.updateIndex(id, content.length, sourceType, sourceDetail);
      this.ids.add(id);
      this.clearMissed(id);
      this.clearUserCleared(id);
      return true;
    } catch (err) {
      Logger.warn('Cache', `write lyrics failed: ${(err as BusinessError).message}`);
      return false;
    }
  }

  /** 删除单曲歌词文件、索引记录与「暂无歌词」标记。 */
  deleteForSong(id: string): void {
    if (id.length === 0) {
      return;
    }
    try {
      const path: string = this.path(id);
      if (fileIo.accessSync(path)) {
        fileIo.unlinkSync(path);
      }
    } catch (err) {
      Logger.warn('Cache', `unlink lyrics failed: ${(err as BusinessError).message}`);
    }
    this.removeIndex(id);
    this.clearMissed(id);
    // 用户主动清除时调用方会在 deleteForSong 之后重新 markUserCleared。
    this.clearUserCleared(id);
  }

  hasLyrics(id: string): boolean {
    try {
      return fileIo.accessSync(this.path(id));
    } catch (err) {
      return false;
    }
  }

  /** 是否已有缓存歌词（走内存索引，不读文件）。 */
  hasCached(id: string): boolean {
    return this.ids.has(id);
  }

  private loadIds(): void {
    this.ids.clear();
    const index: LyricsCacheEntry[] = this.readIndex();
    for (let i = 0; i < index.length; i++) {
      if (index[i].id.length > 0) {
        this.ids.add(index[i].id);
      }
    }
  }

  private loadMisses(): void {
    this.misses.clear();
    const raw: string = this.prefs.get('lyricsMisses', '') as string;
    if (raw.length === 0) {
      return;
    }
    try {
      const ids: string[] = JSON.parse(raw) as string[];
      for (let i = 0; i < ids.length; i++) {
        this.misses.add(ids[i]);
      }
    } catch (err) {
      Logger.warn('Cache', `read lyrics misses failed: ${(err as BusinessError).message}`);
    }
  }

  private persistMisses(): void {
    const ids: string[] = [];
    this.misses.forEach((id: string) => {
      ids.push(id);
    });
    this.prefs.put('lyricsMisses', JSON.stringify(ids));
  }

  markMissed(id: string): void {
    if (this.misses.has(id)) {
      return;
    }
    this.misses.add(id);
    this.persistMisses();
  }

  clearMissed(id: string): void {
    if (!this.misses.has(id)) {
      return;
    }
    this.misses.delete(id);
    this.persistMisses();
  }

  isMissed(id: string): boolean {
    return this.misses.has(id);
  }

  clearMisses(): void {
    this.misses.clear();
    this.prefs.put('lyricsMisses', '');
  }

  private loadUserCleared(): void {
    this.userCleared.clear();
    const raw: string = this.prefs.get('lyricsUserCleared', '') as string;
    if (raw.length === 0) {
      return;
    }
    try {
      const ids: string[] = JSON.parse(raw) as string[];
      if (!Array.isArray(ids)) {
        return;
      }
      for (let i = 0; i < ids.length; i++) {
        if (typeof ids[i] === 'string' && ids[i].length > 0) {
          this.userCleared.add(ids[i]);
        }
      }
    } catch (err) {
      Logger.warn('Cache', `read user-cleared lyrics failed: ${(err as BusinessError).message}`);
    }
  }

  private persistUserCleared(): void {
    const ids: string[] = [];
    this.userCleared.forEach((id: string) => {
      ids.push(id);
    });
    this.prefs.putAndFlush('lyricsUserCleared', JSON.stringify(ids));
  }

  /** 用户主动清除歌词：持久化标记，自动加载不再回填，直到显式检索或新歌词写入。 */
  markUserCleared(id: string): void {
    if (id.length === 0 || this.userCleared.has(id)) {
      return;
    }
    this.userCleared.add(id);
    this.persistUserCleared();
  }

  clearUserCleared(id: string): void {
    if (!this.userCleared.has(id)) {
      return;
    }
    this.userCleared.delete(id);
    this.persistUserCleared();
  }

  isUserCleared(id: string): boolean {
    return this.userCleared.has(id);
  }

  clearUserClearedAll(): void {
    this.userCleared.clear();
    this.prefs.putAndFlush('lyricsUserCleared', '');
  }

  /** 读取歌词来源。 */
  getSource(id: string): LyricsSourceEntry {
    const index: LyricsCacheEntry[] = this.readIndex();
    for (let i = 0; i < index.length; i++) {
      if (index[i].id === id) {
        return new LyricsSourceEntry(index[i].sourceType, index[i].sourceDetail);
      }
    }
    return new LyricsSourceEntry();
  }

  /** 读取单曲在线歌词来源偏好；未设置返回空串。 */
  getSourcePreference(songKey: string): string {
    if (songKey.length === 0) {
      return '';
    }
    const pref: LyricsSourcePreference | undefined = this.readSourcePrefs().get(songKey);
    return pref !== undefined ? pref.source : '';
  }

  /** 手动选择在线歌词源：记录偏好，下次播放该曲时优先使用。 */
  setSourcePreference(songKey: string, source: string): boolean {
    if (songKey.length === 0 || source.length === 0) {
      return false;
    }
    const map: Map<string, LyricsSourcePreference> = this.readSourcePrefs();
    const existing: LyricsSourcePreference | undefined = map.get(songKey);
    if (existing !== undefined && existing.source === source) {
      return false;
    }
    const pref: LyricsSourcePreference = existing !== undefined ? existing : new LyricsSourcePreference();
    pref.songKey = songKey;
    pref.source = source;
    pref.updatedAt = Date.now();
    map.set(songKey, pref);
    this.saveSourcePrefs();
    return true;
  }

  private readSourcePrefs(): Map<string, LyricsSourcePreference> {
    const cached: Map<string, LyricsSourcePreference> | undefined = this.sourcePrefs;
    if (cached !== undefined) {
      return cached;
    }
    const map: Map<string, LyricsSourcePreference> = new Map<string, LyricsSourcePreference>();
    if (!this.prefs.available()) {
      return map;
    }
    const raw: string = this.prefs.get('lyricsSourcePrefs', '') as string;
    if (raw.length > 0) {
      try {
        const parsed: LyricsSourcePreference[] = JSON.parse(raw) as LyricsSourcePreference[];
        for (let i = 0; i < parsed.length; i++) {
          const item: LyricsSourcePreference = parsed[i];
          if (typeof item.songKey !== 'string' || item.songKey.length === 0 ||
            typeof item.source !== 'string' || item.source.length === 0) {
            continue;
          }
          const pref: LyricsSourcePreference = new LyricsSourcePreference();
          pref.songKey = item.songKey;
          pref.source = item.source;
          pref.updatedAt = typeof item.updatedAt === 'number' && !Number.isNaN(item.updatedAt)
            ? item.updatedAt : 0;
          map.set(pref.songKey, pref);
        }
      } catch (err) {
        this.prefs.backupCorruptValue('lyricsSourcePrefs', raw);
      }
    }
    this.sourcePrefs = map;
    return map;
  }

  private saveSourcePrefs(): void {
    const map: Map<string, LyricsSourcePreference> | undefined = this.sourcePrefs;
    if (map === undefined || !this.prefs.available()) {
      return;
    }
    const list: LyricsSourcePreference[] = [];
    map.forEach((pref: LyricsSourcePreference) => {
      list.push(pref);
    });
    this.prefs.put('lyricsSourcePrefs', JSON.stringify(list));
  }

  private readIndex(): LyricsCacheEntry[] {
    if (!this.prefs.available()) {
      return [];
    }
    const raw: string = this.prefs.get('lyricsIndex', '') as string;
    if (raw.length === 0) {
      return [];
    }
    try {
      return JSON.parse(raw) as LyricsCacheEntry[];
    } catch (err) {
      return [];
    }
  }

  private updateIndex(id: string, size: number, sourceType: string, sourceDetail: string): void {
    if (!this.prefs.available()) {
      return;
    }
    const index: LyricsCacheEntry[] = this.readIndex();
    let found: boolean = false;
    for (let i = 0; i < index.length; i++) {
      if (index[i].id === id) {
        index[i].size = size;
        index[i].sourceType = sourceType;
        index[i].sourceDetail = sourceDetail;
        found = true;
        break;
      }
    }
    if (!found) {
      const entry = new LyricsCacheEntry();
      entry.id = id;
      entry.size = size;
      entry.sourceType = sourceType;
      entry.sourceDetail = sourceDetail;
      index.push(entry);
    }
    this.prefs.put('lyricsIndex', JSON.stringify(index));
  }

  private removeIndex(id: string): void {
    this.ids.delete(id);
    if (!this.prefs.available()) {
      return;
    }
    const index: LyricsCacheEntry[] = this.readIndex();
    const next: LyricsCacheEntry[] = [];
    for (let i = 0; i < index.length; i++) {
      if (index[i].id !== id) {
        next.push(index[i]);
      }
    }
    if (next.length !== index.length) {
      this.prefs.put('lyricsIndex', JSON.stringify(next));
    }
  }

  getCacheSize(): number {
    const index: LyricsCacheEntry[] = this.readIndex();
    let total: number = 0;
    for (let i = 0; i < index.length; i++) {
      total += index[i].size;
    }
    return total;
  }

  clearAll(): number {
    let freed: number = 0;
    try {
      const names: string[] = fileIo.listFileSync(this.lyricsDir);
      for (let i = 0; i < names.length; i++) {
        const path: string = `${this.lyricsDir}/${names[i]}`;
        try {
          freed += fileIo.statSync(path).size;
          fileIo.unlinkSync(path);
        } catch (err) {
          Logger.warn('Cache', `unlink failed: ${(err as BusinessError).message}`);
        }
      }
    } catch (err) {
      Logger.warn('Cache', `list lyrics failed: ${(err as BusinessError).message}`);
    }
    if (this.prefs.available()) {
      this.prefs.put('lyricsIndex', '');
    }
    this.ids.clear();
    this.clearMisses();
    this.clearUserClearedAll();
    return freed;
  }
}
