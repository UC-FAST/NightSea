import { Logger } from '../../common/Logger';
import { PreferencesStore } from './PreferencesStore';

/** 封面来源：local = 音频内嵌封面；api = 在线封面源；cloud = 云同步封面。 */
export class CoverSource {
  type: string = '';
  /** 在线封面为源标识（netease/qq/itunes）；本地封面为 embedded。 */
  detail: string = '';

  constructor(type: string = '', detail: string = '') {
    this.type = type;
    this.detail = detail;
  }
}

class CoverSourceEntry {
  id: string = '';
  sourceType: string = '';
  sourceDetail: string = '';
}

/** 封面来源索引与「暂无封面」标记的 Preferences 持久化。 */
export class CoverMetadataStore {
  private static readonly COVER_SOURCE_FLUSH_DELAY_MS: number = 500;
  private prefsStore: PreferencesStore;
  private coverSourceIndex: CoverSourceEntry[] | undefined = undefined;
  private coverSourceMap: Map<string, CoverSourceEntry> = new Map<string, CoverSourceEntry>();
  private coverSourceDirty: boolean = false;
  private coverSourceFlushTimer: number = -1;
  private coverMisses: Set<string> = new Set<string>();

  constructor(prefsStore: PreferencesStore) {
    this.prefsStore = prefsStore;
  }

  init(): void {
    this.loadMisses();
  }

  flush(): void {
    this.flushSources();
  }

  markMissed(id: string): void {
    if (this.coverMisses.has(id)) {
      return;
    }
    this.coverMisses.add(id);
    this.persistMisses();
  }

  clearMissed(id: string): void {
    if (!this.coverMisses.has(id)) {
      return;
    }
    this.coverMisses.delete(id);
    this.persistMisses();
  }

  isMissed(id: string): boolean {
    return this.coverMisses.has(id);
  }

  clearMisses(): void {
    this.coverMisses.clear();
    this.prefsStore.put('coverMisses', '');
  }

  getSource(id: string): CoverSource {
    this.readIndex();
    const entry: CoverSourceEntry | undefined = this.coverSourceMap.get(id);
    if (entry !== undefined) {
      return new CoverSource(entry.sourceType, entry.sourceDetail);
    }
    return new CoverSource();
  }

  setSource(id: string, sourceType: string, sourceDetail: string): void {
    if (!this.prefsStore.available() || sourceType.length === 0) {
      return;
    }
    const index: CoverSourceEntry[] = this.readIndex();
    const existing: CoverSourceEntry | undefined = this.coverSourceMap.get(id);
    if (existing !== undefined) {
      existing.sourceType = sourceType;
      existing.sourceDetail = sourceDetail;
    } else {
      const entry = new CoverSourceEntry();
      entry.id = id;
      entry.sourceType = sourceType;
      entry.sourceDetail = sourceDetail;
      index.push(entry);
      this.coverSourceMap.set(id, entry);
    }
    this.markDirty();
  }

  removeSource(id: string): void {
    if (!this.prefsStore.available()) {
      return;
    }
    const index: CoverSourceEntry[] = this.readIndex();
    if (!this.coverSourceMap.has(id)) {
      return;
    }
    const next: CoverSourceEntry[] = [];
    for (let i = 0; i < index.length; i++) {
      if (index[i].id !== id) {
        next.push(index[i]);
      }
    }
    if (next.length !== index.length) {
      this.coverSourceIndex = next;
      this.rebuildSourceMap(next);
      this.markDirty();
    }
  }

  flushSources(): void {
    if (this.coverSourceFlushTimer >= 0) {
      clearTimeout(this.coverSourceFlushTimer);
      this.coverSourceFlushTimer = -1;
    }
    this.flushNow();
  }

  private loadMisses(): void {
    this.coverMisses.clear();
    const raw: string = this.prefsStore.get('coverMisses', '') as string;
    if (raw.length === 0) {
      return;
    }
    try {
      const parsed: Object = JSON.parse(raw);
      if (!Array.isArray(parsed)) {
        return;
      }
      const ids: string[] = parsed as string[];
      for (let i = 0; i < ids.length; i++) {
        if (typeof ids[i] === 'string' && ids[i].length > 0) {
          this.coverMisses.add(ids[i]);
        }
      }
    } catch (err) {
      Logger.warn('Storage', 'load cover misses failed');
    }
  }

  private persistMisses(): void {
    const ids: string[] = [];
    this.coverMisses.forEach((id: string) => {
      ids.push(id);
    });
    this.prefsStore.put('coverMisses', JSON.stringify(ids));
  }

  private readIndex(): CoverSourceEntry[] {
    if (this.coverSourceIndex !== undefined) {
      return this.coverSourceIndex;
    }
    let index: CoverSourceEntry[] = [];
    if (this.prefsStore.available()) {
      const raw: string = this.prefsStore.get('coverIndex', '') as string;
      if (raw.length > 0) {
        try {
          index = JSON.parse(raw) as CoverSourceEntry[];
        } catch (err) {
          index = [];
        }
      }
    }
    this.coverSourceIndex = index;
    this.rebuildSourceMap(index);
    return index;
  }

  private rebuildSourceMap(index: CoverSourceEntry[]): void {
    this.coverSourceMap.clear();
    for (let i = 0; i < index.length; i++) {
      const entry: CoverSourceEntry = index[i];
      if (entry.id.length > 0 && !this.coverSourceMap.has(entry.id)) {
        this.coverSourceMap.set(entry.id, entry);
      }
    }
  }

  private markDirty(): void {
    this.coverSourceDirty = true;
    if (this.coverSourceFlushTimer >= 0) {
      return;
    }
    this.coverSourceFlushTimer = setTimeout(() => {
      this.coverSourceFlushTimer = -1;
      this.flushNow();
    }, CoverMetadataStore.COVER_SOURCE_FLUSH_DELAY_MS);
  }

  private flushNow(): void {
    if (!this.coverSourceDirty || !this.prefsStore.available()) {
      return;
    }
    const index: CoverSourceEntry[] | undefined = this.coverSourceIndex;
    if (index === undefined) {
      return;
    }
    this.coverSourceDirty = false;
    this.prefsStore.put('coverIndex', JSON.stringify(index));
  }
}
