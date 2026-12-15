import { UIContext } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { image } from '@kit.ImageKit';
import { noteFailure } from '../../common/SafeTask';
import { I18n } from '../../common/I18n';
import { ArrayDataSource } from '../../common/ArrayDataSource';
import { REFRESH_INDICATOR_MIN_MS, TOAST_SHORT_MS } from '../../common/Timing';
import { normalizeRemotePath } from '../../common/WebDavPath';
import { LibraryView, SongGroup } from '../../common/library/LibraryTypes';
import { Song } from '../../model/Song';
import { Playlist } from '../../model/Playlist';
import { WebDavConnection, WebDavEntry } from '../../model/WebDavConnection';
import { WebDavImportView } from '../../service/webdav/WebDavImportController';
import {
  WebDavOnlineMetadataController, WebDavOnlineMetadataHost, WebDavOnlineMetadataResult,
  WebDavOnlineMetadataTarget
} from '../../service/webdav/WebDavOnlineMetadataController';
import { PlayerViewModel } from '../../viewmodel/PlayerViewModel';
import { LibrarySelection } from '../../viewmodel/LibrarySelection';
import { LibraryViewState } from '../../viewmodel/LibraryViewState';
import { PlaylistPickerController } from '../../viewmodel/controllers/PlaylistPickerController';
import { IndexListPresenter } from './IndexListPresenter';
import { IndexDetailPresenter } from './IndexDetailPresenter';
import { NasLibraryAdapter } from './NasLibraryAdapter';
import { IndexSearchSortController } from './IndexSearchSortController';
import { IndexScrollController } from './IndexScrollController';
import { isDetailViewIn, isGroupDetailIn, isGroupListMode, isPlaylistDetailIn } from './IndexViewQueries';

/** NAS 元数据刷新与目录重建交错时，延迟统一校正，避免每条结果整表派生。 */
const NAS_DETAIL_RECONCILE_MS: number = 300;

export interface IndexBrowseHost {
  getUIContext: () => UIContext;
  toast: (message: string, duration: number) => void;
  syncSources: () => void;
  syncVisibleItemStates: () => void;
  isSoleNasConnectionRoot: () => boolean;
  refreshNasTabsAfterConnectionsChanged: () => void;
  exitApplication: () => void;
}

/**
 * Index 的浏览流程：歌单/分组/NAS 二级页的进入与返回、NAS 在线元数据与行刷新、
 * 列表点歌/全部播放入口与下拉刷新。
 */
export class IndexBrowseController {
  private nasMetadata: WebDavOnlineMetadataController | undefined = undefined;
  /** 当前 NAS 打开请求令牌：切换连接时旧请求完成结果丢弃。 */
  private nasOpenToken: number = 0;
  /** 已进入二级页的连接：登录重试与打开流程都会触发入场，只执行一次。 */
  private nasBrowseEntryHandledId: string = '';
  /** NAS 详情当前显示顺序的 songId -> index；元数据结果只刷新目标行。 */
  private nasDetailIndexById: Map<string, number> = new Map<string, number>();
  private nasDetailDirty: boolean = false;
  private nasDetailReconcileTimer: number = -1;
  private readonly vm: PlayerViewModel;
  private readonly state: LibraryViewState;
  private readonly selection: LibrarySelection;
  private readonly picker: PlaylistPickerController;
  private readonly nasAdapter: NasLibraryAdapter;
  private readonly listPresenter: IndexListPresenter;
  private readonly detailPresenter: IndexDetailPresenter;
  private readonly detailSources: ArrayDataSource<Song>[];
  private readonly search: IndexSearchSortController;
  private readonly scroll: IndexScrollController;
  private readonly host: IndexBrowseHost;

  constructor(vm: PlayerViewModel, state: LibraryViewState, selection: LibrarySelection,
    picker: PlaylistPickerController, nasAdapter: NasLibraryAdapter, listPresenter: IndexListPresenter,
    detailPresenter: IndexDetailPresenter, detailSources: ArrayDataSource<Song>[],
    search: IndexSearchSortController, scroll: IndexScrollController, host: IndexBrowseHost) {
    this.vm = vm;
    this.state = state;
    this.selection = selection;
    this.picker = picker;
    this.nasAdapter = nasAdapter;
    this.listPresenter = listPresenter;
    this.detailPresenter = detailPresenter;
    this.detailSources = detailSources;
    this.search = search;
    this.scroll = scroll;
    this.host = host;
  }

  private isDetailView(mode: number = this.state.viewMode): boolean {
    return isDetailViewIn(this.state, mode);
  }

  private isPlaylistDetail(): boolean {
    return isPlaylistDetailIn(this.state, this.state.viewMode);
  }

  private detailSongs(applySource: boolean = true): Song[] {
    return this.detailPresenter.detailSongs(this.state.viewMode, applySource);
  }

  // ---------------- NAS 在线元数据 ----------------

  /** NAS 在线元数据队列：只在可见范围触发，结果只回写内存中的 Song。 */
  ensureNasMetadataController(): void {
    if (this.nasMetadata !== undefined) {
      return;
    }
    const host: WebDavOnlineMetadataHost = {
      resolveSource: (connectionId: string, remotePath: string) =>
        this.vm.nasImporter.resolveStreamSource(connectionId, remotePath),
      saveCover: (songId: string, pixelMap: image.PixelMap): Promise<string> =>
        this.vm.saveOnlineCover(songId, pixelMap),
      onMetadata: (target: WebDavOnlineMetadataTarget,
        result: WebDavOnlineMetadataResult): void => {
        if (!this.nasAdapter.applyMetadata(target, result)) {
          return;
        }
        this.state.nasMetadataRevision++;
        const current: Song | undefined = this.vm.currentSong();
        const isCurrent: boolean = current !== undefined && current.id === target.songId;
        if (result.coverPath.length > 0 && isCurrent) {
          this.vm.notifyOnlineCoverChanged();
        }
        if (this.vm.isOnlinePlayback() && isCurrent && current !== undefined &&
          this.vm.lyricsLines.length === 0 && !this.vm.lyricsLoading) {
          this.vm.lyrics.clearOnlineLyricsMiss(target.songId);
          this.vm.lyrics.ensureLyricsForCurrent();
        }
        if (this.state.viewMode === LibraryView.NAS && this.isDetailView()) {
          // 元数据只更新行内容，保持当前显示顺序；仅手动排序/刷新/搜索变化才重排。
          this.notifyNasMetadataRow(target.songId);
        }
      },
      onFailed: (target: WebDavOnlineMetadataTarget): void => {
        this.nasAdapter.markMetadataAttempted(target.songId);
      }
    };
    this.nasMetadata = new WebDavOnlineMetadataController(host);
  }

  ensureNasMetadataForRange(first: number, last: number): void {
    if (this.nasMetadata === undefined || first < 0) {
      return;
    }
    const songs: Song[] = this.detailSources[LibraryView.NAS].toArray();
    if (songs.length === 0) {
      return;
    }
    const start: number = Math.max(0, first);
    const end: number = Math.min(songs.length - 1, last + 4);
    const targets: WebDavOnlineMetadataTarget[] = [];
    for (let i = start; i <= end; i++) {
      const target: WebDavOnlineMetadataTarget | undefined = this.nasAdapter.metadataTarget(songs[i]);
      if (target !== undefined) {
        targets.push(target);
      }
    }
    if (targets.length > 0) {
      this.nasMetadata.ensure(targets);
    }
  }

  /** 以当前 NAS 二级页可见范围补齐元数据。 */
  ensureNasMetadataForVisibleDetail(): void {
    this.ensureNasMetadataForRange(this.scroll.detailVisibleFirst[LibraryView.NAS],
      this.scroll.detailVisibleLast[LibraryView.NAS]);
  }

  resetNasMetadata(): void {
    if (this.nasMetadata !== undefined) {
      this.nasMetadata.reset();
    }
  }

  /** 二级页可见范围：记录范围，NAS 页同时按范围补齐元数据。 */
  onDetailVisibleRange(mode: number, first: number, last: number): void {
    this.scroll.onDetailVisibleRange(mode, first, last);
    if (mode === LibraryView.NAS) {
      this.ensureNasMetadataForRange(first, last);
    }
  }

  rebuildNasDetailIndex(): void {
    this.nasDetailIndexById = new Map<string, number>();
    const songs: Song[] = this.detailSources[LibraryView.NAS].toArray();
    for (let i = 0; i < songs.length; i++) {
      this.nasDetailIndexById.set(songs[i].id, i);
    }
  }

  /** 元数据只刷新目标行；数据源对象已过期时置脏，稍后统一校正。 */
  private notifyNasMetadataRow(songId: string): void {
    const live: Song | undefined = this.nasAdapter.currentSong(songId);
    const index: number | undefined = this.nasDetailIndexById.get(songId);
    if (live !== undefined && index !== undefined &&
      this.detailSources[LibraryView.NAS].getData(index) === live) {
      this.detailSources[LibraryView.NAS].notifyRange(index, index);
      return;
    }
    this.nasDetailDirty = true;
    this.scheduleNasDetailReconcile();
  }

  private scheduleNasDetailReconcile(): void {
    if (this.nasDetailReconcileTimer >= 0) {
      clearTimeout(this.nasDetailReconcileTimer);
    }
    this.nasDetailReconcileTimer = setTimeout(() => {
      this.nasDetailReconcileTimer = -1;
      this.flushNasDetailReconcile();
    }, NAS_DETAIL_RECONCILE_MS);
  }

  private flushNasDetailReconcile(): void {
    if (!this.nasDetailDirty) {
      return;
    }
    this.nasDetailDirty = false;
    if (this.state.viewMode !== LibraryView.NAS || !this.isDetailView()) {
      return;
    }
    const songs: Song[] = this.detailPresenter.detailSongs(LibraryView.NAS, true);
    this.detailSources[LibraryView.NAS].setItemsIfChanged(songs);
    this.rebuildNasDetailIndex();
    const first: number = Math.max(0, this.scroll.detailVisibleFirst[LibraryView.NAS]);
    const last: number = this.scroll.detailVisibleLast[LibraryView.NAS];
    this.detailSources[LibraryView.NAS].notifyRange(first, last);
  }

  /** aboutToDisappear：取消待执行的 NAS 详情校正。 */
  disposeReconcile(): void {
    if (this.nasDetailReconcileTimer >= 0) {
      clearTimeout(this.nasDetailReconcileTimer);
      this.nasDetailReconcileTimer = -1;
    }
    this.nasDetailDirty = false;
  }

  /** aboutToDisappear：释放 NAS 元数据队列。 */
  disposeMetadata(): void {
    if (this.nasMetadata !== undefined) {
      this.nasMetadata.dispose();
      this.nasMetadata = undefined;
    }
  }

  // ---------------- 二级页进入/返回 ----------------

  /** 登录重试成功后控制器切到 BROWSE：此时补做 NAS 二级页入场。 */
  onNasImporterViewChanged(): void {
    if (this.vm.nasImporter.view !== WebDavImportView.BROWSE) {
      this.nasBrowseEntryHandledId = '';
      return;
    }
    this.enterNasBrowseAfterConnect(this.vm.nasImporter.activeConnectionId);
  }

  /** 打开分组二级页；与歌单详情保持同一套状态。*/
  openGroup(group: SongGroup): void {
    if (this.state.viewMode === LibraryView.NAS) {
      this.openNasConnection(group);
      return;
    }
    this.host.getUIContext().getFocusController().clearFocus();
    const next: string[] = this.state.selectedGroupKeys.slice();
    next[this.state.viewMode] = group.key;
    this.state.selectedGroupKeys = next;
    if (this.state.viewMode === LibraryView.ALBUMS) {
      this.vm.trackNumbers.ensureForSongs(group.songs);
    }
    this.search.clearSearchText();
    this.state.showSearchBar = false;
    this.scroll.setActiveLetter(this.state.viewMode, '');
    this.scroll.resetDetailRange(this.state.viewMode);
    this.scroll.resetDetailScroll(this.state.viewMode);
  }

  openNasConnection(group: SongGroup): void {
    const connection: WebDavConnection | undefined =
      this.nasAdapter.connectionForGroupKey(group.key, this.vm.nasImporter.connections);
    if (connection === undefined) {
      return;
    }
    if (this.vm.nasImporter.connectingConnectionId === connection.id) {
      return;
    }
    const token: number = ++this.nasOpenToken;
    this.host.getUIContext().getFocusController().clearFocus();
    if (this.selection.manageMode) {
      this.selection.exit();
    }
    this.vm.nasImporter.connectAndBrowse(connection).then(() => {
      if (token !== this.nasOpenToken) {
        return;
      }
      if (this.state.viewMode !== LibraryView.NAS ||
        this.vm.nasImporter.activeConnectionId !== connection.id ||
        this.vm.nasImporter.view !== WebDavImportView.BROWSE) {
        this.clearNasDetailKey();
        this.vm.nasImporter.closeBrowse();
        this.host.syncSources();
        this.host.syncVisibleItemStates();
        return;
      }
      this.enterNasBrowseAfterConnect(connection.id);
    }).catch((err: BusinessError) => {
      if (token !== this.nasOpenToken) {
        return;
      }
      noteFailure('Index', 'openNasConnection', err);
      this.clearNasDetailKey();
      this.vm.nasImporter.closeBrowse();
      this.host.syncSources();
      this.host.syncVisibleItemStates();
    });
  }

  /** 连接成功且仍停留在 NAS 浏览态时进入二级页；打开连接与登录重试共用，只执行一次。 */
  private enterNasBrowseAfterConnect(connectionId: string): void {
    if (connectionId.length === 0 ||
      this.state.viewMode !== LibraryView.NAS ||
      this.vm.nasImporter.activeConnectionId !== connectionId ||
      this.vm.nasImporter.view !== WebDavImportView.BROWSE ||
      this.nasBrowseEntryHandledId === connectionId) {
      return;
    }
    this.nasBrowseEntryHandledId = connectionId;
    const nextKeys: string[] = this.state.selectedGroupKeys.slice();
    nextKeys[LibraryView.NAS] = connectionId;
    this.state.selectedGroupKeys = nextKeys;
    this.search.applyNasEntrySortMode();
    this.scroll.setActiveLetter(LibraryView.NAS, '');
    this.scroll.resetDetailRange(LibraryView.NAS);
    this.scroll.resetDetailScroll(LibraryView.NAS);
    if (this.nasMetadata !== undefined) {
      this.nasMetadata.reset();
    }
    this.search.clearSearchText();
    this.state.showSearchBar = false;
    this.host.syncSources();
    this.host.syncVisibleItemStates();
    this.ensureNasMetadataForVisibleDetail();
  }

  clearNasDetailKey(): void {
    this.nasBrowseEntryHandledId = '';
    const next: string[] = this.state.selectedGroupKeys.slice();
    next[LibraryView.NAS] = '';
    this.state.selectedGroupKeys = next;
    this.nasAdapter.resetBrowsing();
    if (this.nasMetadata !== undefined) {
      this.nasMetadata.reset();
    }
  }

  private closeNasDetail(): void {
    if (this.vm.nasImporter.currentPath !== '/') {
      this.search.clearSearchText();
      if (this.nasMetadata !== undefined) {
        this.nasMetadata.reset();
      }
      this.vm.nasImporter.goParent().then(() => {
        this.host.syncSources();
        this.host.syncVisibleItemStates();
      }).catch((err: BusinessError) => {
        noteFailure('Index', 'closeNasDetail', err);
      });
      return;
    }
    if (this.host.isSoleNasConnectionRoot()) {
      this.host.exitApplication();
      return;
    }
    this.vm.nasImporter.closeBrowse();
    this.clearNasDetailKey();
    this.search.clearSearchText();
    this.scroll.setActiveLetter(LibraryView.NAS, '');
    this.host.syncSources();
    this.host.syncVisibleItemStates();
  }

  private closeGroupDetail(): void {
    const next: string[] = this.state.selectedGroupKeys.slice();
    next[this.state.viewMode] = '';
    this.state.selectedGroupKeys = next;
    this.search.clearSearchText();
    this.scroll.setActiveLetter(this.state.viewMode, '');
  }

  /** 二级页返回：歌单详情与分组详情走同一入口。*/
  closeDetailView(): void {
    if (this.state.viewMode === LibraryView.NAS) {
      this.closeNasDetail();
      return;
    }
    if (this.isPlaylistDetail()) {
      this.closePlaylist();
    } else {
      this.closeGroupDetail();
    }
  }

  /** 当前二级页对应的分组；根列表返回 undefined。mode 必须是页面自身的分类。*/
  currentGroup(mode: number = this.state.viewMode): SongGroup | undefined {
    if (!isGroupDetailIn(this.state, mode)) {
      return undefined;
    }
    if (mode === LibraryView.NAS) {
      const key: string = this.state.selectedGroupKeys[LibraryView.NAS];
      if (key.length === 0 || this.vm.nasImporter.activeConnectionId !== key) {
        return undefined;
      }
      return this.nasAdapter.currentGroup(key, this.vm.nasImporter.activeConnectionName,
        this.vm.nasImporter.currentPath, this.vm.nasImporter.entries);
    }
    const groups: SongGroup[] = this.listPresenter.buildGroups(mode);
    for (let i = 0; i < groups.length; i++) {
      if (groups[i].key === this.state.selectedGroupKeys[mode]) {
        return groups[i];
      }
    }
    return undefined;
  }

  currentPlaylist(): Playlist | undefined {
    return this.vm.playlistManager.getPlaylist(this.state.selectedPlaylistId);
  }

  openPlaylist(id: string): void {
    this.host.getUIContext().getFocusController().clearFocus();
    this.state.selectedPlaylistId = id;
    this.search.clearSearchText();
    this.state.showSearchBar = false;
    this.scroll.setActiveLetter(LibraryView.PLAYLISTS, '');
    this.scroll.resetDetailRange(LibraryView.PLAYLISTS);
    this.scroll.resetDetailScroll(LibraryView.PLAYLISTS);
  }

  private closePlaylist(): void {
    this.state.selectedPlaylistId = '';
    this.search.clearSearchText();
    this.scroll.setActiveLetter(LibraryView.PLAYLISTS, '');
    this.picker.closeSongPicker();
    this.picker.pickerSearch = '';
  }

  /** 分组被删空后自动退回根列表，避免停留在空二级页。*/
  ensureGroupDetailValid(): void {
    const next: string[] = this.state.selectedGroupKeys.slice();
    let changed: boolean = false;
    for (let mode = 0; mode < next.length; mode++) {
      if (!isGroupListMode(mode) || next[mode].length === 0) {
        continue;
      }
      if (mode === LibraryView.NAS) {
        const active: boolean = this.vm.nasImporter.activeConnectionId === next[mode] &&
          this.vm.nasImporter.view === WebDavImportView.BROWSE;
        if (!this.groupExists(mode, next[mode]) || !active) {
          next[mode] = '';
          changed = true;
          this.vm.nasImporter.closeBrowse();
          this.nasAdapter.resetBrowsing();
        }
        continue;
      }
      if (!this.groupExists(mode, next[mode])) {
        next[mode] = '';
        changed = true;
      }
    }
    if (changed) {
      this.state.selectedGroupKeys = next;
    }
  }

  private groupExists(mode: number, key: string): boolean {
    if (mode === LibraryView.NAS) {
      for (let i = 0; i < this.vm.nasImporter.connections.length; i++) {
        if (this.vm.nasImporter.connections[i].id === key) {
          return true;
        }
      }
      return false;
    }
    const groups: SongGroup[] = this.listPresenter.buildGroups(mode);
    for (let i = 0; i < groups.length; i++) {
      if (groups[i].key === key) {
        return true;
      }
    }
    return false;
  }

  // ---------------- 点歌 / 全部播放 ----------------

  /** NAS 二级页可播放歌曲：保持当前排序/搜索结果，排除子文件夹。 */
  nasPlayableSongs(): Song[] {
    return this.nasAdapter.audioSongs(this.detailSongs());
  }

  private togglePlaybackIfCurrent(song: Song): boolean {
    const current: Song | undefined = this.vm.currentSong();
    if (!(current !== undefined && current.id === song.id)) {
      return false;
    }
    this.vm.toggle();
    return true;
  }

  playFromList(song: Song): void {
    if (this.togglePlaybackIfCurrent(song)) {
      return;
    }
    const index: number = this.vm.songs.indexOf(song);
    if (index >= 0) {
      // 从音乐库点歌时退出歌单队列，按音乐库顺序继续
      this.vm.clearPlayQueue();
      this.vm.playIndex(index);
    }
  }

  /** 歌单详情点歌：保留歌单队列，从点击的歌曲开始继续。*/
  private playFromPlaylist(song: Song): void {
    if (this.togglePlaybackIfCurrent(song)) {
      return;
    }
    if (this.state.selectedPlaylistId.length > 0 &&
      this.vm.playPlaylistSong(this.state.selectedPlaylistId, song.id)) {
      return;
    }
    this.playFromList(song);
  }

  /** NAS 二级页：文件夹进入下一层，音频普通点击不响应。 */
  playDetailSongOrOpenFolder(song: Song): void {
    if (this.state.viewMode !== LibraryView.NAS) {
      this.playFromDetail(song);
      return;
    }
    const entry: WebDavEntry | undefined = this.nasAdapter.entryForSong(song);
    if (entry === undefined) {
      return;
    }
    if (!entry.isDirectory) {
      if (this.togglePlaybackIfCurrent(song)) {
        return;
      }
      const songs: Song[] = this.detailSongs()
        .filter((item: Song): boolean => !this.nasAdapter.isDirectorySong(item));
      if (songs.length > 0) {
        this.vm.playNasOnline(songs, song.id);
      }
      return;
    }
    if (this.selection.manageMode) {
      this.selection.exit();
    }
    this.search.clearSearchText();
    this.state.showSearchBar = false;
    if (this.nasMetadata !== undefined) {
      this.nasMetadata.reset();
    }
    this.vm.nasImporter.enter(entry).then(() => {
      this.host.syncSources();
      this.host.syncVisibleItemStates();
      this.ensureNasMetadataForVisibleDetail();
    }).catch((err: BusinessError) => {
      noteFailure('Index', 'enterNasFolder', err);
    });
  }

  /** 二级页点歌：歌单按歌单队列播放，歌手/专辑/文件夹按当前分组队列播放。*/
  private playFromDetail(song: Song): void {
    if (this.togglePlaybackIfCurrent(song)) {
      return;
    }
    if (this.isPlaylistDetail()) {
      this.playFromPlaylist(song);
      return;
    }
    if (!this.vm.playSongsFrom(this.detailSongs(), song.id)) {
      this.playFromList(song);
    }
  }

  /** 全部播放当前二级页歌曲：队列按当前列表顺序。*/
  playDetailAll(): void {
    if (this.state.viewMode === LibraryView.NAS) {
      if (!this.isDetailView()) {
        return;
      }
      const songs: Song[] = this.nasPlayableSongs();
      if (songs.length === 0) {
        this.host.toast(I18n.t('no_songs_title'), TOAST_SHORT_MS);
        return;
      }
      this.vm.playNasOnline(songs, songs[0].id);
      return;
    }
    const source: Song[] = this.detailSources[this.state.viewMode].toArray();
    const songs: Song[] = source.length > 0 ? source : this.detailSongs();
    if (songs.length === 0) {
      const message: string = this.search.isSearching()
        ? I18n.t('no_matching_song_title')
        : (this.isPlaylistDetail() ? I18n.t('playlist_has_no_songs') : I18n.t('no_songs_title'));
      this.host.toast(message, TOAST_SHORT_MS);
      return;
    }
    this.vm.playSongs(songs);
  }

  playAllFromCurrentDisplay(): void {
    if (this.state.viewMode === LibraryView.NAS) {
      return;
    }
    const songs: Song[] = this.listPresenter.playAllSongsForView();
    if (songs.length === 0) {
      return;
    }
    this.vm.playSongs(songs);
  }

  // ---------------- 下拉刷新 ----------------

  /**
   * 下拉刷新：刷新头按最短显示时间立即收起，本地云表重载与云端同步转后台；
   * 同步完成后的 sync listener 会再次刷新列表与封面。
   */
  onPullRefresh(): void {
    this.state.listRefreshing = true;
    if (this.state.viewMode === LibraryView.NAS) {
      if (this.nasMetadata !== undefined) {
        this.nasMetadata.reset();
      }
      if (this.isDetailView()) {
        this.vm.nasImporter.refreshCurrentPath().then(() => {
          this.host.syncSources();
          this.host.syncVisibleItemStates();
          this.ensureNasMetadataForVisibleDetail();
          this.finishNasRefresh();
        }).catch((err: BusinessError) => {
          noteFailure('Index', 'refreshNasPath', err);
          this.finishNasRefresh();
        });
      } else {
        this.vm.nasImporter.refreshConnections();
        this.host.syncSources();
        this.host.syncVisibleItemStates();
        this.host.refreshNasTabsAfterConnectionsChanged();
        this.finishNasRefresh();
      }
      return;
    }
    this.vm.cloudLibrary.refreshLibraryFromCloudForPull();
    setTimeout(() => {
      this.state.listRefreshing = false;
      this.vm.covers.refreshMissingCovers();
    }, REFRESH_INDICATOR_MIN_MS);
  }

  private finishNasRefresh(): void {
    setTimeout(() => {
      this.state.listRefreshing = false;
    }, REFRESH_INDICATOR_MIN_MS);
  }

  /** 上传到 NAS 完成后：若当前正浏览同一目标目录，自动刷新该目录。 */
  onNasUploadFinished(connectionId: string, remotePath: string): void {
    if (this.state.viewMode !== LibraryView.NAS || !this.isDetailView()) {
      return;
    }
    if (this.vm.nasImporter.activeConnectionId !== connectionId ||
      this.vm.nasImporter.currentPath !== normalizeRemotePath(remotePath)) {
      return;
    }
    if (this.nasMetadata !== undefined) {
      this.nasMetadata.reset();
    }
    this.vm.nasImporter.refreshCurrentPath().then(() => {
      this.host.syncSources();
      this.host.syncVisibleItemStates();
      this.ensureNasMetadataForVisibleDetail();
    }).catch((err: BusinessError) => {
      noteFailure('Index', 'refreshNasAfterUpload', err);
    });
  }
}
