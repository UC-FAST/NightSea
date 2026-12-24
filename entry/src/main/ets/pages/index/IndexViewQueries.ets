import { SongSortMode } from '../../model/Song';
import { sameArrayItems } from '../../common/ArrayUtils';
import { LibraryView } from '../../common/library/LibraryTypes';
import { LibraryViewState } from '../../viewmodel/LibraryViewState';

/**
 * Index 曲库视图的纯判定：只读 LibraryViewState 的 @Trace 字段，
 * build 期间调用时读取即建立 V2 依赖，与原先 Index 私有方法的读取路径一致。
 */

/** 歌手/专辑/文件夹/NAS 根页：每组一行，点击进入二级歌曲页。*/
export function isGroupListMode(mode: number): boolean {
  return mode === LibraryView.ARTISTS || mode === LibraryView.ALBUMS ||
    mode === LibraryView.FOLDERS || mode === LibraryView.NAS;
}

/** 歌手/专辑/文件夹二级页是否打开。*/
export function isGroupDetailIn(state: LibraryViewState, mode: number): boolean {
  return isGroupListMode(mode) && state.selectedGroupKeys[mode].length > 0;
}

export function isPlaylistDetailIn(state: LibraryViewState, mode: number): boolean {
  return mode === LibraryView.PLAYLISTS && state.selectedPlaylistId.length > 0;
}

/** 歌手/专辑/文件夹/歌单共用同一套二级页；按传入页面 mode 判定，非激活页预加载时也能正确派生。*/
export function isDetailViewIn(state: LibraryViewState, mode: number): boolean {
  return isPlaylistDetailIn(state, mode) || isGroupDetailIn(state, mode);
}

export function managesPlaylists(state: LibraryViewState): boolean {
  return state.viewMode === LibraryView.PLAYLISTS && !isPlaylistDetailIn(state, state.viewMode);
}

export function managesConnections(state: LibraryViewState): boolean {
  return state.viewMode === LibraryView.NAS && !isDetailViewIn(state, state.viewMode);
}

/** NAS 标签页登录框/失败 Toast 仅在 NAS 标签页前台可见且无半模态遮挡时允许弹出。 */
export function isNasTabPageActive(viewMode: number, pageIndex: number, pageVisible: boolean,
  sheetOpen: boolean): boolean {
  return pageVisible && !sheetOpen && pageIndex === 0 && viewMode === LibraryView.NAS;
}

/** 当前分类页上方是否盖有二级页/选歌面板：覆盖层打开时根列表只隐藏不销毁。*/
export function libraryOverlayOpenIn(state: LibraryViewState, mode: number): boolean {
  if (mode === LibraryView.PLAYLISTS) {
    return isPlaylistDetailIn(state, mode);
  }
  return isGroupDetailIn(state, mode);
}

export function sameTabOrder(left: number[], right: number[]): boolean {
  return sameArrayItems(left, right);
}

export function firstNonNasMode(order: number[]): number {
  for (let i = 0; i < order.length; i++) {
    if (order[i] !== LibraryView.NAS) {
      return order[i];
    }
  }
  return LibraryView.SONGS;
}

/** NAS 没有本地播放统计：最近播放/播放次数回退到添加时间。 */
export function nasSortMode(mode: SongSortMode): SongSortMode {
  if (mode === SongSortMode.RECENT || mode === SongSortMode.PLAY_COUNT) {
    return SongSortMode.ADDED_AT;
  }
  return mode;
}
