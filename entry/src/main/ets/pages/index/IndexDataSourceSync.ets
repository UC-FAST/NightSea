import { ArrayDataSource } from '../../common/ArrayDataSource';
import { LibraryView, SongGroup } from '../../common/library/LibraryTypes';
import { Playlist } from '../../model/Playlist';
import { Song } from '../../model/Song';
import { LibraryViewState } from '../../viewmodel/LibraryViewState';
import { IndexDetailPresenter } from './IndexDetailPresenter';
import { IndexListPresenter } from './IndexListPresenter';

/** 分组封面异步补齐时节流重建间隔，避免批量恢复封面时频繁重建全部歌手/专辑/文件夹。 */
const GROUP_COVER_REFRESH_MS: number = 800;
/** 歌单卡片封面/摘要节流刷新间隔，避免封面批量恢复时频繁重建歌单列表。 */
const PLAYLIST_COVER_REFRESH_MS: number = 1200;

export interface IndexDataSourceSyncHost {
  getSongsSource: () => ArrayDataSource<Song>;
  getGroupSources: () => ArrayDataSource<SongGroup>[];
  getPlaylistsSource: () => ArrayDataSource<Playlist>;
  getDetailSources: () => ArrayDataSource<Song>[];
  getListPresenter: () => IndexListPresenter;
  getDetailPresenter: () => IndexDetailPresenter;
  getState: () => LibraryViewState;
  isGroupListMode: (mode: number) => boolean;
  isGroupDetail: (mode: number) => boolean;
  isPlaylistDetail: (mode: number) => boolean;
  getUiKey: () => string;
  getSongsVisibleFirst: () => number;
  getSongsVisibleLast: () => number;
  getRootVisibleFirst: (mode: number) => number;
  getRootVisibleLast: (mode: number) => number;
  getDetailVisibleFirst: (mode: number) => number;
  getDetailVisibleLast: (mode: number) => number;
}

/**
 * Index 的 LazyForEach 数据源同步器。
 *
 * 只负责“什么时候 setItems / notifyRange”，不改写任何派生逻辑；
 * 保留 Index 原触发顺序，避免管理态复选框与滚动位置回归。
 */
export class IndexDataSourceSync {
  private host: IndexDataSourceSyncHost;
  private lastUiStateKey: string = '';
  private groupCoverRefreshTimer: number = -1;
  private playlistCoverRefreshTimer: number = -1;

  constructor(host: IndexDataSourceSyncHost) {
    this.host = host;
  }

  /** 按指定页面 mode 把即时派生结果同步进对应 LazyForEach 数据源；非激活页预取同样可用。 */
  syncSourceForMode(mode: number): void {
    if (mode === LibraryView.SONGS) {
      this.host.getSongsSource().setItemsIfChanged(this.host.getListPresenter().gridSongs());
      return;
    }
    if (this.host.isGroupListMode(mode)) {
      if (this.host.isGroupDetail(mode)) {
        this.host.getDetailSources()[mode].setItemsIfChanged(
          this.host.getDetailPresenter().detailSongs(mode, true));
      } else {
        this.host.getGroupSources()[mode].setItemsIfChanged(
          this.host.getListPresenter().buildGroups(mode));
      }
      return;
    }
    if (mode === LibraryView.PLAYLISTS) {
      if (this.host.isPlaylistDetail(mode)) {
        this.host.getDetailSources()[mode].setItemsIfChanged(
          this.host.getDetailPresenter().detailSongs(mode, true));
      } else {
        this.host.getPlaylistsSource().setItemsIfChanged(this.host.getDetailPresenter().visiblePlaylists());
      }
    }
  }

  /** 把 @Trace 数据的即时派生结果同步进 LazyForEach 数据源；内容未变化时跳过。 */
  syncSources(): void {
    this.syncSourceForMode(this.host.getState().viewMode);
  }

  /** 只通知当前可见范围重新取状态，不重建整张列表。 */
  syncVisibleItemStates(): void {
    const key: string = this.host.getUiKey();
    if (key === this.lastUiStateKey) {
      return;
    }
    this.lastUiStateKey = key;
    const mode: number = this.host.getState().viewMode;
    if (mode === LibraryView.SONGS) {
      this.host.getSongsSource().notifyRange(this.host.getSongsVisibleFirst(),
        this.host.getSongsVisibleLast());
      return;
    }
    if (this.host.isPlaylistDetail(mode) || this.host.isGroupDetail(mode)) {
      this.host.getDetailSources()[mode].notifyRange(this.host.getDetailVisibleFirst(mode),
        this.host.getDetailVisibleLast(mode));
      return;
    }
    // 管理态复选框：歌单根列表与分组根列表同样需要刷新可见项。
    if (mode === LibraryView.PLAYLISTS) {
      this.host.getPlaylistsSource().notifyRange(this.host.getRootVisibleFirst(mode),
        this.host.getRootVisibleLast(mode));
      return;
    }
    if (this.host.isGroupListMode(mode)) {
      this.host.getGroupSources()[mode].notifyRange(this.host.getRootVisibleFirst(mode),
        this.host.getRootVisibleLast(mode));
    }
  }

  /** 列表输入变化：丢弃可见项 key，下一次 syncVisibleItemStates 必然刷新。 */
  invalidate(): void {
    this.lastUiStateKey = '';
  }

  /** 歌单根列表可见时，节流刷新卡片封面与摘要（首曲封面可能异步补齐）。 */
  schedulePlaylistCoverRefresh(): void {
    const mode: number = this.host.getState().viewMode;
    if (mode !== LibraryView.PLAYLISTS || this.host.isPlaylistDetail(mode)) {
      return;
    }
    if (this.playlistCoverRefreshTimer >= 0) {
      return;
    }
    this.playlistCoverRefreshTimer = setTimeout(() => {
      this.playlistCoverRefreshTimer = -1;
      const current: number = this.host.getState().viewMode;
      if (current === LibraryView.PLAYLISTS && !this.host.isPlaylistDetail(current)) {
        this.host.getPlaylistsSource().notifyRange(
          this.host.getRootVisibleFirst(LibraryView.PLAYLISTS),
          this.host.getRootVisibleLast(LibraryView.PLAYLISTS));
      }
    }, PLAYLIST_COVER_REFRESH_MS);
  }

  /** 当前在歌手/专辑/文件夹根列表时，节流触发分组重建以刷新分组封面。 */
  scheduleGroupCoverRefresh(): void {
    const mode: number = this.host.getState().viewMode;
    if (!this.host.isGroupListMode(mode) || this.host.isGroupDetail(mode)) {
      return;
    }
    if (this.groupCoverRefreshTimer >= 0) {
      return;
    }
    this.groupCoverRefreshTimer = setTimeout(() => {
      this.groupCoverRefreshTimer = -1;
      const current: number = this.host.getState().viewMode;
      if (this.host.isGroupListMode(current) && !this.host.isGroupDetail(current)) {
        this.syncSources();
      }
    }, GROUP_COVER_REFRESH_MS);
  }

  /** Tabs 切换/页面离开：取消待执行的封面重建。 */
  cancelCoverRefresh(): void {
    if (this.groupCoverRefreshTimer >= 0) {
      clearTimeout(this.groupCoverRefreshTimer);
      this.groupCoverRefreshTimer = -1;
    }
    if (this.playlistCoverRefreshTimer >= 0) {
      clearTimeout(this.playlistCoverRefreshTimer);
      this.playlistCoverRefreshTimer = -1;
    }
  }

  dispose(): void {
    this.cancelCoverRefresh();
    this.lastUiStateKey = '';
  }
}
