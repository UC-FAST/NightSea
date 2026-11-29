import { Song } from '../../model/Song';
import { SongSourceFilter } from '../../common/library/LibraryTypes';

export function normalizeSourceFilter(value: number): number {
  if (value === SongSourceFilter.LOCAL || value === SongSourceFilter.CLOUD) {
    return value;
  }
  return SongSourceFilter.ALL;
}

/** 全部 → 本地 → 云端 → 全部。 */
export function nextSourceFilter(current: number): number {
  if (current === SongSourceFilter.ALL) {
    return SongSourceFilter.LOCAL;
  }
  if (current === SongSourceFilter.LOCAL) {
    return SongSourceFilter.CLOUD;
  }
  return SongSourceFilter.ALL;
}

export function songMatchesSource(song: Song, filter: number): boolean {
  if (filter === SongSourceFilter.LOCAL) {
    return !song.cloudOnly;
  }
  if (filter === SongSourceFilter.CLOUD) {
    return song.cloudOnly;
  }
  return true;
}
