import { PlayStat } from '../../model/PlayStat';
import { Song } from '../../model/Song';
import { SongKey } from '../../common/SongKey';
import { SongMetaRow } from '../../model/SongMetaRow';
import { Logger } from '../../common/Logger';
import { SettingsAccess } from '../../common/SettingsAccess';
import { PlayStatsStore } from '../../service/storage/PlayStatsStore';

/** 播放统计：加载/迁移、单行持久化、云端 playCount 合并、播放计数。 */
export class PlayStatsController {
  private stats: PlayStatsStore;
  private settings: SettingsAccess;
  private songById: (id: string) => Song | undefined;
  private onSongMetaNeeded: (songId: string) => void;
  private onChanged: (countChanged: boolean) => void;

  private playStats: Map<string, PlayStat> = new Map<string, PlayStat>();
  private playCounted: boolean = false;

  constructor(stats: PlayStatsStore, settings: SettingsAccess,
    songById: (id: string) => Song | undefined,
    onSongMetaNeeded: (songId: string) => void,
    onChanged: (countChanged: boolean) => void) {
    this.stats = stats;
    this.settings = settings;
    this.songById = songById;
    this.onSongMetaNeeded = onSongMetaNeeded;
    this.onChanged = onChanged;
  }

  loadAndMigrate(): void {
    this.playStats.clear();
    const stats: PlayStat[] = this.stats.loadPlayStats();
    if (this.stats.didPlayStatsLoadFail()) {
      return;
    }
    const keyedBySongKey: boolean = this.settings.getBoolean('playStatsKeyedBySongKey', false);
    if (keyedBySongKey) {
      for (let i = 0; i < stats.length; i++) {
        if (stats[i].id.length > 0) {
          this.playStats.set(stats[i].id, stats[i]);
        }
      }
      return;
    }
    for (let i = 0; i < stats.length; i++) {
      const old: PlayStat = stats[i];
      if (old.id.length === 0) {
        continue;
      }
      const song: Song | undefined = this.songById(old.id);
      if (song === undefined) {
        continue;
      }
      const key: string = SongKey.of(song);
      const existing: PlayStat | undefined = this.playStats.get(key);
      if (existing === undefined) {
        const migrated: PlayStat = new PlayStat();
        migrated.id = key;
        migrated.count = old.count;
        migrated.lastPlayedAt = old.lastPlayedAt;
        this.playStats.set(key, migrated);
      } else {
        existing.count += old.count;
        existing.lastPlayedAt = Math.max(existing.lastPlayedAt, old.lastPlayedAt);
      }
    }
    this.settings.putBoolean('playStatsKeyedBySongKey', true);
    this.save();
  }

  get(song: Song): PlayStat | undefined {
    return this.playStats.get(SongKey.of(song));
  }

  statForKey(key: string): PlayStat | undefined {
    return this.playStats.get(key);
  }

  isCounted(): boolean {
    return this.playCounted;
  }

  mergeCloud(metas: SongMetaRow[]): boolean {
    let changed: boolean = false;
    for (const meta of metas) {
      if (meta.songKey.length === 0 || meta.playCount <= 0) {
        continue;
      }
      const existing: PlayStat | undefined = this.playStats.get(meta.songKey);
      if (existing === undefined) {
        const stat: PlayStat = new PlayStat();
        stat.id = meta.songKey;
        stat.count = meta.playCount;
        this.playStats.set(meta.songKey, stat);
        changed = true;
      } else if (meta.playCount > existing.count) {
        existing.count = meta.playCount;
        changed = true;
      }
    }
    if (changed) {
      const list: PlayStat[] = [];
      this.playStats.forEach((stat: PlayStat) => {
        list.push(stat);
      });
      this.stats.savePlayStats(list);
    }
    return changed;
  }

  /** 实际播放时间累计到整首 75% 后记一次播放；同一次播放只计一次。 */
  recordPlay(songId: string): boolean {
    if (songId.length === 0 || this.playCounted) {
      return false;
    }
    const song: Song | undefined = this.songById(songId);
    if (song === undefined) {
      return false;
    }
    this.playCounted = true;
    const key: string = SongKey.of(song);
    const existing: PlayStat | undefined = this.playStats.get(key);
    const stat: PlayStat = existing !== undefined ? existing : new PlayStat();
    stat.id = key;
    stat.count += 1;
    stat.lastPlayedAt = Date.now();
    this.playStats.set(key, stat);
    this.persist(stat, songId);
    this.onChanged(true);
    Logger.info('Stats', `counted ${songId}`);
    return true;
  }

  /** 开始播放时只更新最近播放时间，不增加播放次数。 */
  markRecent(songId: string): void {
    if (songId.length === 0) {
      return;
    }
    const song: Song | undefined = this.songById(songId);
    if (song === undefined) {
      return;
    }
    const key: string = SongKey.of(song);
    const existing: PlayStat | undefined = this.playStats.get(key);
    const stat: PlayStat = existing !== undefined ? existing : new PlayStat();
    stat.id = key;
    stat.lastPlayedAt = Date.now();
    this.playStats.set(key, stat);
    this.persist(stat, songId);
    this.onChanged(false);
  }

  resetCounted(): void {
    this.playCounted = false;
  }

  private save(): void {
    const list: PlayStat[] = [];
    this.playStats.forEach((stat: PlayStat) => {
      list.push(stat);
    });
    this.stats.savePlayStats(list);
    this.onSongMetaNeeded('');
  }

  private persist(stat: PlayStat, songId: string): void {
    if (this.stats.savePlayStat(stat)) {
      this.onSongMetaNeeded(songId);
      return;
    }
    this.save();
  }
}
