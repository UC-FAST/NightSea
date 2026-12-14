import { CacheService } from '../../service/CacheService';
import {
  DETAIL_SORT_ASC_KEY_PREFIX, DETAIL_SORT_MODE_KEY_PREFIX,
  GROUP_SORT_ASC_KEY_PREFIX, PLAYLIST_SORT_ASC_KEY, PLAYLIST_SORT_MODE_KEY
} from '../../common/library/LibraryConstants';
import { LibraryView, PlaylistSortMode } from '../../common/library/LibraryTypes';
import { SongSortMode } from '../../model/Song';

const GROUP_SORT_MODES: number[] = [
  LibraryView.FOLDERS,
  LibraryView.ARTISTS,
  LibraryView.ALBUMS,
  LibraryView.NAS
];
const DETAIL_SORT_SLOTS: number = 6;

/** 一级歌单排序字段：仅允许名称/创建时间，非法值回退名称。 */
export function loadPlaylistSortMode(cache: CacheService): number {
  const raw: number = cache.getNumber(PLAYLIST_SORT_MODE_KEY, PlaylistSortMode.NAME);
  return raw === PlaylistSortMode.CREATED_AT ? PlaylistSortMode.CREATED_AT : PlaylistSortMode.NAME;
}

export function savePlaylistSortMode(cache: CacheService, mode: number): void {
  cache.putNumber(PLAYLIST_SORT_MODE_KEY,
    mode === PlaylistSortMode.CREATED_AT ? PlaylistSortMode.CREATED_AT : PlaylistSortMode.NAME);
}

export function loadPlaylistSortAscending(cache: CacheService): boolean {
  return cache.getBoolean(PLAYLIST_SORT_ASC_KEY, true);
}

export function savePlaylistSortAscending(cache: CacheService, ascending: boolean): void {
  cache.putBoolean(PLAYLIST_SORT_ASC_KEY, ascending);
}

/** 读取各一级分组页方向；未保存过的页面默认升序。 */
export function loadGroupSortAscending(cache: CacheService): boolean[] {
  const values: boolean[] = [true, true, true, true, true, true];
  for (let i = 0; i < GROUP_SORT_MODES.length; i++) {
    const mode: number = GROUP_SORT_MODES[i];
    values[mode] = cache.getBoolean(`${GROUP_SORT_ASC_KEY_PREFIX}${mode}`, true);
  }
  return values;
}

export function saveGroupSortAscending(cache: CacheService, values: boolean[]): void {
  for (let i = 0; i < GROUP_SORT_MODES.length; i++) {
    const mode: number = GROUP_SORT_MODES[i];
    if (mode >= 0 && mode < values.length) {
      cache.putBoolean(`${GROUP_SORT_ASC_KEY_PREFIX}${mode}`, values[mode]);
    }
  }
}

/** 二级页字段按分类校验：-1（继承）或该分类排序面板提供的字段。 */
function normalizeDetailSortMode(mode: number, raw: number): number {
  if (raw === -1) {
    return -1;
  }
  if (mode === LibraryView.NAS) {
    return raw === SongSortMode.TITLE || raw === SongSortMode.ADDED_AT ||
      raw === SongSortMode.REMOTE_ORDER ? raw : -1;
  }
  if (mode === LibraryView.ALBUMS) {
    return raw === SongSortMode.TITLE || raw === SongSortMode.ADDED_AT ||
      raw === SongSortMode.RECENT || raw === SongSortMode.PLAY_COUNT ||
      raw === SongSortMode.TRACK_NO ? raw : -1;
  }
  if (mode === LibraryView.PLAYLISTS || mode === LibraryView.FOLDERS ||
    mode === LibraryView.ARTISTS) {
    return raw === SongSortMode.TITLE || raw === SongSortMode.ADDED_AT ||
      raw === SongSortMode.RECENT || raw === SongSortMode.PLAY_COUNT ? raw : -1;
  }
  return -1;
}

export function loadDetailSortModes(cache: CacheService): number[] {
  const values: number[] = [-1, -1, -1, -1, -1, -1];
  for (let i = 0; i < DETAIL_SORT_SLOTS; i++) {
    values[i] = normalizeDetailSortMode(i,
      cache.getNumber(`${DETAIL_SORT_MODE_KEY_PREFIX}${i}`, -1));
  }
  return values;
}

export function loadDetailSortAscending(cache: CacheService): boolean[] {
  const values: boolean[] = [true, true, true, true, true, true];
  for (let i = 0; i < DETAIL_SORT_SLOTS; i++) {
    values[i] = cache.getBoolean(`${DETAIL_SORT_ASC_KEY_PREFIX}${i}`, true);
  }
  return values;
}

export function saveDetailSort(cache: CacheService, mode: number, sortMode: number,
  ascending: boolean): void {
  if (mode < 0 || mode >= DETAIL_SORT_SLOTS) {
    return;
  }
  cache.putNumber(`${DETAIL_SORT_MODE_KEY_PREFIX}${mode}`,
    normalizeDetailSortMode(mode, sortMode));
  cache.putBoolean(`${DETAIL_SORT_ASC_KEY_PREFIX}${mode}`, ascending);
}
