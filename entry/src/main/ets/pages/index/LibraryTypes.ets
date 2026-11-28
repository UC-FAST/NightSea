import { Song, SongSortMode } from '../../model/Song';

export class SortOption {
  mode: SongSortMode;
  labelKey: string;

  constructor(mode: SongSortMode, labelKey: string) {
    this.mode = mode;
    this.labelKey = labelKey;
  }
}

export const SORT_OPTIONS: SortOption[] = [
  new SortOption(SongSortMode.ADDED_AT, 'date_added'),
  new SortOption(SongSortMode.TITLE, 'sort_name'),
  new SortOption(SongSortMode.RECENT, 'recently_played'),
  new SortOption(SongSortMode.PLAY_COUNT, 'play_count_label')
];

/** 列表分类方式；枚举值仅作为页面逻辑 ID，与顶栏可拖动顺序无关。 */
export enum LibraryView {
  SONGS = 0,
  PLAYLISTS = 1,
  FOLDERS = 2,
  ARTISTS = 3,
  ALBUMS = 4
}

/** 曲库来源筛选：按设备上是否已有音频文件区分。 */
export enum SongSourceFilter {
  ALL = 0,
  LOCAL = 1,
  CLOUD = 2
}

export class SourceFilterOption {
  value: number;
  labelKey: string;

  constructor(value: number, labelKey: string) {
    this.value = value;
    this.labelKey = labelKey;
  }
}

export const SOURCE_FILTER_OPTIONS: SourceFilterOption[] = [
  new SourceFilterOption(SongSourceFilter.ALL, 'source_all'),
  new SourceFilterOption(SongSourceFilter.LOCAL, 'source_local'),
  new SourceFilterOption(SongSourceFilter.CLOUD, 'source_cloud')
];

export class PlaylistSortOption {
  mode: number;
  labelKey: string;

  constructor(mode: number, labelKey: string) {
    this.mode = mode;
    this.labelKey = labelKey;
  }
}

/** 歌单根列表排序：0 名称，1 创建时间。 */
export const PLAYLIST_SORT_OPTIONS: PlaylistSortOption[] = [
  new PlaylistSortOption(0, 'sort_name'),
  new PlaylistSortOption(1, 'date_created')
];

export function sourceFilterIconName(value: number): string {
  if (value === SongSourceFilter.LOCAL) {
    return 'sdcard';
  }
  if (value === SongSourceFilter.CLOUD) {
    return 'cloud';
  }
  return 'stack';
}

export function sourceFilterToastKey(value: number): string {
  if (value === SongSourceFilter.LOCAL) {
    return 'source_toast_local';
  }
  if (value === SongSourceFilter.CLOUD) {
    return 'source_toast_cloud';
  }
  return 'source_toast_all';
}

/** 标签文案 key，下标必须与 LibraryView 枚举值一致。 */
export const VIEW_TABS: string[] = [
  'tab_songs', 'tab_playlists', 'tab_folders', 'tab_artists', 'tab_albums'
];

/** 顶栏标签默认显示顺序；枚举值仍是各页面的逻辑 ID。 */
export const DEFAULT_TAB_ORDER: number[] = [
  LibraryView.SONGS,
  LibraryView.PLAYLISTS,
  LibraryView.FOLDERS,
  LibraryView.ARTISTS,
  LibraryView.ALBUMS
];

/** 当前打开的底部 Sheet，同一时间只允许一个。 */
export enum SheetKind {
  NONE = 0,
  SORT = 1,
  QUEUE = 2,
  IMPORT = 3,
  CREATE = 4,
  PLAYLIST_PICKER = 5,
  SONG_ACTIONS = 6,
  SONG_INFO = 7,
  PLAYLIST_SORT = 8
}

/** 列表分组：歌曲视图按首字母，文件夹/歌手/专辑按名称。 */
export class SongGroup {
  key: string = '';
  title: string = '';
  subtitle: string = '';
  coverPath: string = '';
  songs: Song[] = [];
}
