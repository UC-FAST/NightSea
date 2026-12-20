import { Song, SongSortMode } from '../../model/Song';

/** 点击排序行时如何决定升/降序；KEEP 保留当前方向。 */
export enum SortSelectionDirection {
  KEEP = 0,
  ASCENDING = 1,
  DESCENDING = 2
}

export class SortOptionSpec {
  mode: number;
  labelKey: string;
  onSelectDirection: SortSelectionDirection;

  constructor(mode: number, labelKey: string, onSelectDirection: SortSelectionDirection) {
    this.mode = mode;
    this.labelKey = labelKey;
    this.onSelectDirection = onSelectDirection;
  }
}

/** 行点击后的升降序；方向按钮不经过这里，只做纯翻转。 */
export function resolveAscending(direction: SortSelectionDirection, currentAscending: boolean): boolean {
  if (direction === SortSelectionDirection.ASCENDING) {
    return true;
  }
  if (direction === SortSelectionDirection.DESCENDING) {
    return false;
  }
  return currentAscending;
}

export const SONG_SORT_OPTIONS: SortOptionSpec[] = [
  new SortOptionSpec(SongSortMode.ADDED_AT, 'date_added', SortSelectionDirection.KEEP),
  new SortOptionSpec(SongSortMode.TITLE, 'sort_name', SortSelectionDirection.KEEP),
  new SortOptionSpec(SongSortMode.RECENT, 'recently_played', SortSelectionDirection.DESCENDING),
  new SortOptionSpec(SongSortMode.PLAY_COUNT, 'play_count_label', SortSelectionDirection.DESCENDING)
];

/** 专辑二级页专用：按内嵌标签音轨号排序，不加入全局排序列表。 */
export const TRACK_NUMBER_SORT_OPTION: SortOptionSpec =
  new SortOptionSpec(SongSortMode.TRACK_NO, 'track_number', SortSelectionDirection.ASCENDING);
export const ALBUM_SORT_OPTIONS: SortOptionSpec[] = SONG_SORT_OPTIONS.concat([TRACK_NUMBER_SORT_OPTION]);
/** NAS 没有本地播放统计：不提供最近播放/播放次数排序。 */
export const NAS_SORT_OPTIONS: SortOptionSpec[] = [
  new SortOptionSpec(SongSortMode.REMOTE_ORDER, 'sort_remote_order', SortSelectionDirection.KEEP),
  new SortOptionSpec(SongSortMode.ADDED_AT, 'date_added', SortSelectionDirection.KEEP),
  new SortOptionSpec(SongSortMode.TITLE, 'sort_name', SortSelectionDirection.KEEP)
];

/** 列表分类方式；枚举值仅作为页面逻辑 ID，与顶栏可拖动顺序无关。 */
export enum LibraryView {
  SONGS = 0,
  PLAYLISTS = 1,
  FOLDERS = 2,
  ARTISTS = 3,
  ALBUMS = 4,
  NAS = 5
}

/** 曲库来源筛选：按设备上是否已有音频文件区分。 */
export enum SongSourceFilter {
  ALL = 0,
  LOCAL = 1,
  CLOUD = 2
}

/** 歌单根列表排序方式。 */
export enum PlaylistSortMode {
  NAME = 0,
  CREATED_AT = 1
}

/** 歌单根列表排序：名称保留当前方向，创建时间默认降序。 */
export const PLAYLIST_SORT_OPTIONS: SortOptionSpec[] = [
  new SortOptionSpec(PlaylistSortMode.NAME, 'sort_name', SortSelectionDirection.KEEP),
  new SortOptionSpec(PlaylistSortMode.CREATED_AT, 'date_created', SortSelectionDirection.DESCENDING)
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
  'tab_songs', 'tab_playlists', 'tab_folders', 'tab_artists', 'tab_albums', 'tab_nas'
];

/** 顶栏标签默认显示顺序；枚举值仍是各页面的逻辑 ID。 */
export const DEFAULT_TAB_ORDER: number[] = [
  LibraryView.SONGS,
  LibraryView.PLAYLISTS,
  LibraryView.FOLDERS,
  LibraryView.ARTISTS,
  LibraryView.ALBUMS,
  LibraryView.NAS
];

/** 当前打开的底部 Sheet，同一时间只允许一个。 */
export enum SheetKind {
  NONE = 0,
  SORT = 1,
  QUEUE = 2,
  IMPORT = 3,
  PLAYLIST_NAME = 4,
  PLAYLIST_PICKER = 5,
  SONG_ACTIONS = 6,
  SONG_INFO = 7,
  PLAYLIST_SORT = 8,
  SPEED = 9,
  SETTINGS = 10,
  SONG_META = 11,
  GROUP_SONGS = 12,
  LYRICS_APPLY = 13,
  EDIT_PLAYLIST = 14,
  NAS_CONNECTIONS = 15,
  SYNC_FOLDERS = 16,
  NAS_UPLOAD = 17,
  UPLOAD_TARGET = 18
}

/** 歌词菜单内部子页；歌词源与偏移只在 SONG_ACTIONS 的歌词模式内切换。 */
export enum LyricsSubmenu {
  NONE = 0,
  SOURCES = 1,
  OFFSET = 2
}

/** 列表分组：歌曲视图按首字母，文件夹/歌手/专辑按名称。 */
export class SongGroup {
  key: string = '';
  title: string = '';
  subtitle: string = '';
  coverPath: string = '';
  songs: Song[] = [];
  /** 集合行尾文案；非空时优先于默认歌曲数量。 */
  countText: string = '';
  /** 是否显示歌曲数量；连接等非歌曲分组关闭。 */
  showCount: boolean = true;
  /** 集合封面替代图标；非空时集合行/卡显示图标而不是封面。 */
  iconName: string = '';
}

/** 空库时，依赖歌曲的根页需禁用搜索/布局/排序/管理；歌单与 NAS 根页保持可用。 */
export function songRootActionsDisabled(viewMode: number, detailView: boolean,
  libraryEmpty: boolean): boolean {
  if (detailView || !libraryEmpty) {
    return false;
  }
  return viewMode === LibraryView.SONGS || viewMode === LibraryView.FOLDERS ||
    viewMode === LibraryView.ARTISTS || viewMode === LibraryView.ALBUMS;
}
