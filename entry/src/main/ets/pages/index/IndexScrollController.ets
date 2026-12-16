import { Song } from '../../model/Song';
import { FAVORITE_PLAYLIST_ID, Playlist } from '../../model/Playlist';
import { I18n } from '../../common/I18n';
import { PinyinHelper } from '../../common/PinyinHelper';
import { TimerBag } from '../../common/TimerBag';
import { ArrayDataSource } from '../../common/ArrayDataSource';
import { DETAIL_SCROLL_DELAY_MS, LOCATE_FAIL_FEEDBACK_MS, LOCATE_SMOOTH_AFTER_JUMP_MS } from '../../common/Timing';
import { Theme } from '../../common/Theme';
import { LibraryView, SongGroup } from '../../common/library/LibraryTypes';
import { INDEX_BAR_RESERVED_WIDTH } from '../../common/library/LibraryConstants';
import { isInitialGroupedMode } from '../../common/library/LibraryData';
import { LocateScrollPlan, planLocateScroll } from '../../common/library/LocateScrollPlan';
import { sameStringArray } from '../../common/library/LibraryIndexLetters';
import { PlayerViewModel } from '../../viewmodel/PlayerViewModel';
import { LibrarySelection } from '../../viewmodel/LibrarySelection';
import { LibraryViewState } from '../../viewmodel/LibraryViewState';
import { IndexListPresenter } from './IndexListPresenter';
import { IndexDetailPresenter } from './IndexDetailPresenter';
import { IndexTouchController } from './IndexTouchController';
import { isDetailViewIn, isGroupDetailIn, isPlaylistDetailIn } from './IndexViewQueries';

export interface IndexScrollHost {
  toast: (message: string, duration: number) => void;
  /** 定位失败信号：递增 Index 的 @Local locateFailureVersion。 */
  bumpLocateFailure: () => void;
  isCompactScreen: () => boolean;
  openGroup: (group: SongGroup) => void;
  openPlaylist: (playlistId: string) => void;
}

/** 根列表/二级页列表的滚动容器与数据源引用：均为 Index 生命周期内不变的实例。 */
export class IndexScrollTargets {
  songsSource: ArrayDataSource<Song>;
  detailSources: ArrayDataSource<Song>[];
  pageScrollers: ListScroller[];
  detailScrollers: ListScroller[];
  groupSources: ArrayDataSource<SongGroup>[];
  playlistsSource: ArrayDataSource<Playlist>;

  constructor(songsSource: ArrayDataSource<Song>, detailSources: ArrayDataSource<Song>[],
    pageScrollers: ListScroller[], detailScrollers: ListScroller[],
    groupSources: ArrayDataSource<SongGroup>[], playlistsSource: ArrayDataSource<Playlist>) {
    this.songsSource = songsSource;
    this.detailSources = detailSources;
    this.pageScrollers = pageScrollers;
    this.detailScrollers = detailScrollers;
    this.groupSources = groupSources;
    this.playlistsSource = playlistsSource;
  }
}

/**
 * Index 的可见范围记录、字母索引联动/跳转、二级页滚动重置与「定位当前歌曲」。
 * 可见范围是普通字段（非状态），只在滚动回调中写入、在恢复/定位时读取。
 */
export class IndexScrollController {
  songsVisibleFirst: number = 0;
  songsVisibleLast: number = 24;
  /** 歌单/文件夹/歌手/专辑根列表各自的首个可见项。*/
  rootVisibleFirst: number[] = [0, 0, 0, 0, 0, 0];
  rootVisibleLast: number[] = [24, 24, 24, 24, 24, 24];
  detailVisibleFirst: number[] = [0, 0, 0, 0, 0, 0];
  detailVisibleLast: number[] = [24, 24, 24, 24, 24, 24];
  /** 各标签最近一次的索引字母，内容不变时保持数组引用稳定。*/
  private indexLettersCache: string[][] = [[], [], [], [], [], []];
  /** 定位滚动令牌：新的定位请求使尚未执行的平滑居中失效。 */
  private locateScrollToken: number = 0;
  private readonly vm: PlayerViewModel;
  private readonly state: LibraryViewState;
  private readonly selection: LibrarySelection;
  private readonly listPresenter: IndexListPresenter;
  private readonly detailPresenter: IndexDetailPresenter;
  private readonly indexTouch: IndexTouchController;
  private readonly targets: IndexScrollTargets;
  private readonly delayedUiTasks: TimerBag;
  private readonly host: IndexScrollHost;

  constructor(vm: PlayerViewModel, state: LibraryViewState, selection: LibrarySelection,
    listPresenter: IndexListPresenter, detailPresenter: IndexDetailPresenter, indexTouch: IndexTouchController,
    targets: IndexScrollTargets, delayedUiTasks: TimerBag, host: IndexScrollHost) {
    this.vm = vm;
    this.state = state;
    this.selection = selection;
    this.listPresenter = listPresenter;
    this.detailPresenter = detailPresenter;
    this.indexTouch = indexTouch;
    this.targets = targets;
    this.delayedUiTasks = delayedUiTasks;
    this.host = host;
  }

  private hasCurrent(): boolean {
    return this.vm.currentSong() !== undefined;
  }

  private currentSongId(): string {
    const song: Song | undefined = this.vm.currentSong();
    return song !== undefined ? song.id : '';
  }

  private detailSongs(applySource: boolean = true): Song[] {
    return this.detailPresenter.detailSongs(this.state.viewMode, applySource);
  }

  // ---------------- 字母索引 ----------------

  indexLetters(mode: number = this.state.viewMode): string[] {
    const next: string[] = this.listPresenter.indexLetters(mode);
    if (mode < 0 || mode >= this.indexLettersCache.length) {
      return next;
    }
    // 内容不变时复用同一数组：滚动中切换高亮字母会重算页面参数，新数组会让 AlphabetIndexer 重置条目。
    const prev: string[] = this.indexLettersCache[mode];
    if (sameStringArray(prev, next)) {
      return prev;
    }
    this.indexLettersCache[mode] = next;
    return next;
  }

  /** 二级页首字母：仅在详情页显式按歌名排序时显示，避免同字母歌曲不连续。*/
  detailIndexLetters(mode: number): string[] {
    return this.detailPresenter.detailIndexLetters(mode, this.targets.detailSources[mode].toArray());
  }

  /** 二级页索引侧基础预留：索引可见时为索引槽宽度，否则为页面留白。 */
  detailPaddingRight(mode: number): number {
    return this.detailIndexLetters(mode).length > 0
      ? INDEX_BAR_RESERVED_WIDTH : Theme.PAGE_PADDING;
  }

  setActiveLetter(mode: number, letter: string): void {
    const next: string[] = this.state.pageActiveLetters.slice();
    next[mode] = letter;
    this.state.pageActiveLetters = next;
  }

  /** 二级页点击字母：使用首字母下标缓存，避免每次拖动都扫描全列表。*/
  private jumpToDetailLetterNow(mode: number, letter: string): void {
    const target: number = this.detailPresenter.detailLetterFirstIndex(mode, letter,
      this.targets.detailSources[mode].toArray());
    if (target < 0) {
      return;
    }
    try {
      this.targets.detailScrollers[mode].scrollToIndex(target, false, ScrollAlign.START);
    } catch (err) { // silent-ok: 字母定位失败时保持当前滚动位置
    }
  }

  // ---------------- 可见范围 ----------------

  /** 根列表可见范围：歌曲页联动网格字母索引，分组页联动分组首字母。 */
  onRootVisibleRange(mode: number, first: number, last: number): void {
    if (mode === LibraryView.SONGS) {
      this.songsVisibleFirst = first;
      this.songsVisibleLast = last;
      this.onGridScrollIndex(first);
      return;
    }
    const source: ArrayDataSource<SongGroup> = this.targets.groupSources[mode];
    const count: number = source.totalCount();
    let visibleFirst: number = first;
    let visibleLast: number = last;
    if (mode === LibraryView.NAS && count > 0) {
      // NAS 根列表末尾有「添加连接」磁贴，不能保存成连接数组下标。
      const maxIndex: number = count - 1;
      visibleFirst = Math.min(first, maxIndex);
      visibleLast = Math.min(last, maxIndex);
    }
    this.rootVisibleFirst[mode] = visibleFirst;
    this.rootVisibleLast[mode] = visibleLast;
    if (this.indexTouch.isTouching() || this.indexTouch.isScrollGuarded()) {
      return;
    }
    if (visibleFirst < 0 || visibleFirst >= count) {
      return;
    }
    const group: SongGroup | undefined = source.getData(visibleFirst);
    if (group === undefined) {
      return;
    }
    const groupedByName: boolean = isInitialGroupedMode(mode);
    const letter: string = groupedByName ? PinyinHelper.initial(group.title) : group.key;
    this.indexTouch.scheduleActiveLetter(mode, letter);
  }

  private onGridScrollIndex(start: number): void {
    if (this.indexTouch.isTouching() || this.indexTouch.isScrollGuarded()) {
      return;
    }
    if (this.indexLettersCache[LibraryView.SONGS].length === 0) {
      return;
    }
    const index: number = start;
    if (index < 0 || index >= this.targets.songsSource.totalCount()) {
      return;
    }
    const song: Song = this.targets.songsSource.getData(index);
    if (song === undefined) {
      return;
    }
    const letter: string = PinyinHelper.initial(song.title);
    this.indexTouch.scheduleActiveLetter(LibraryView.SONGS, letter);
  }

  onPlaylistScrollIndex(start: number, last: number): void {
    const source: ArrayDataSource<Playlist> = this.targets.playlistsSource;
    const count: number = source.totalCount();
    // 末尾还有一个「新建歌单」磁贴；恢复位置时不能保存越界索引。
    this.rootVisibleFirst[LibraryView.PLAYLISTS] =
      count > 0 ? Math.min(start, count - 1) : 0;
    this.rootVisibleLast[LibraryView.PLAYLISTS] =
      count > 0 ? Math.min(last, count - 1) : 0;
    if (this.indexTouch.isTouching() || this.indexTouch.isScrollGuarded()) {
      return;
    }
    if (this.indexLettersCache[LibraryView.PLAYLISTS].length === 0) {
      return;
    }
    const index: number = start;
    if (index < 0 || index >= count) {
      return;
    }
    const playlist: Playlist | undefined = source.getData(index);
    if (playlist === undefined) {
      return;
    }
    // 置顶收藏无字母归属，保持当前高亮。
    if (playlist.id === FAVORITE_PLAYLIST_ID) {
      return;
    }
    const letter: string = PinyinHelper.initial(I18n.displayPlaylistName(playlist));
    this.indexTouch.scheduleActiveLetter(LibraryView.PLAYLISTS, letter);
  }

  /** 二级页可见范围：返回后用于恢复与定位。 */
  onDetailVisibleRange(mode: number, first: number, last: number): void {
    this.detailVisibleFirst[mode] = first;
    this.detailVisibleLast[mode] = last;
  }

  /** 打开二级页时可见范围归零，与列表回顶保持一致。 */
  resetDetailRange(mode: number): void {
    this.detailVisibleFirst[mode] = 0;
    this.detailVisibleLast[mode] = 24;
  }

  // ---------------- 字母跳转 ----------------

  private scrollToGridGroup(groups: SongGroup[], groupIndex: number, smooth: boolean = true): void {
    if (groupIndex < 0 || groupIndex >= groups.length) {
      return;
    }
    let songIndex: number = 0;
    for (let i = 0; i < groupIndex; i++) {
      songIndex += groups[i].songs.length;
    }
    try {
      this.targets.pageScrollers[LibraryView.SONGS].scrollToIndex(songIndex, smooth, ScrollAlign.START);
    } catch (err) { // silent-ok: 分组定位失败时保持当前滚动位置
    }
  }

  /** 实际执行索引定位；不修改高亮，由松手/非触摸路径统一提交。*/
  applyIndexJump(mode: number, letter: string, detail: boolean): void {
    if (detail) {
      this.jumpToDetailLetterNow(mode, letter);
      return;
    }
    if (mode === LibraryView.PLAYLISTS) {
      this.jumpToPlaylistLetterNow(letter);
      return;
    }
    if (mode === LibraryView.SONGS) {
      const groups: SongGroup[] = this.listPresenter.buildGroups(mode);
      const groupedByName: boolean = isInitialGroupedMode(mode);
      let target: number = -1;
      for (let i = 0; i < groups.length; i++) {
        const key: string = groupedByName ? PinyinHelper.initial(groups[i].title) : groups[i].key;
        if (key === letter) {
          target = i;
          break;
        }
        if (target < 0 && letter !== '#' && key > letter) {
          target = i;
        }
      }
      if (target >= 0) {
        this.scrollToGridGroup(groups, target, false);
      }
      return;
    }
    const source: ArrayDataSource<SongGroup> = this.targets.groupSources[mode];
    const count: number = source.totalCount();
    const groupedByName: boolean = isInitialGroupedMode(mode);
    let target: number = -1;
    for (let i = 0; i < count; i++) {
      const group: SongGroup | undefined = source.getData(i);
      if (group === undefined) {
        continue;
      }
      const key: string = groupedByName ? PinyinHelper.initial(group.title) : group.key;
      if (key === letter) {
        target = i;
        break;
      }
      if (target < 0 && letter !== '#' && key > letter) {
        target = i;
      }
    }
    if (target >= 0) {
      this.scrollToFlatIndex(mode, target, false);
    }
  }

  /** 歌单页按名称首字母跳转；置顶的「我的收藏」不参与字母定位。*/
  private jumpToPlaylistLetterNow(letter: string): void {
    const source: ArrayDataSource<Playlist> = this.targets.playlistsSource;
    const count: number = source.totalCount();
    const first: Playlist | undefined = count > 0 ? source.getData(0) : undefined;
    const start: number = first !== undefined && first.id === FAVORITE_PLAYLIST_ID ? 1 : 0;
    let target: number = -1;
    for (let i = start; i < count; i++) {
      const playlist: Playlist | undefined = source.getData(i);
      if (playlist === undefined) {
        continue;
      }
      const key: string = PinyinHelper.initial(I18n.displayPlaylistName(playlist));
      if (key === letter) {
        target = i;
        break;
      }
      if (target < 0 && letter !== '#' && key > letter) {
        target = i;
      }
    }
    if (target >= 0) {
      this.scrollToFlatIndex(LibraryView.PLAYLISTS, target, false);
    }
  }

  /** 平铺列表按条目滚动。*/
  private scrollToFlatIndex(mode: number, itemIndex: number, smooth: boolean = true): void {
    if (itemIndex < 0) {
      return;
    }
    try {
      this.targets.pageScrollers[mode].scrollToIndex(itemIndex, smooth, ScrollAlign.START);
    } catch (err) { // silent-ok: 条目定位失败时保持当前滚动位置
    }
  }

  /** 根列表按分组行滚动：每组固定占一个列表项。*/
  private scrollToGroup(mode: number, groups: SongGroup[], index: number, smooth: boolean = true): void {
    if (index < 0 || index >= groups.length) {
      return;
    }
    this.scrollToFlatIndex(mode, index, smooth);
  }

  // ---------------- 定位当前歌曲 ----------------

  /** 定位失败：提示原因并驱动悬浮定位按钮短暂显示失败图标。 */
  private reportLocateFailure(messageKey: string): void {
    this.host.bumpLocateFailure();
    this.host.toast(I18n.t(messageKey), LOCATE_FAIL_FEEDBACK_MS);
  }

  /** 定位到当前播放歌曲：根分组页打开对应二级页，二级页内直接居中歌曲。*/
  locateCurrentSong(): void {
    if (!this.hasCurrent()) {
      return;
    }
    const mode: number = this.state.viewMode;
    const currentId: string = this.currentSongId();
    if (mode === LibraryView.SONGS) {
      this.listPresenter.gridSongs();
      const flatIndex: number = this.listPresenter.flattenedIndexOf(currentId);
      if (flatIndex >= 0) {
        this.locateScrollTo(this.targets.pageScrollers[mode], flatIndex, this.songsVisibleFirst,
          this.songsVisibleLast, this.targets.songsSource.totalCount());
        return;
      }
      this.reportLocateFailure('current_song_not_in_list');
      return;
    }
    if (mode === LibraryView.PLAYLISTS) {
      this.locateInPlaylists();
      return;
    }
    if (isGroupDetailIn(this.state, mode)) {
      const index: number = this.detailSongIndex(currentId);
      if (index >= 0) {
        this.scrollDetailToSong(mode, index);
        return;
      }
      this.reportLocateFailure('current_song_not_in_list');
      return;
    }
    const source: ArrayDataSource<SongGroup> = this.targets.groupSources[mode];
    const count: number = source.totalCount();
    for (let g = 0; g < count; g++) {
      const group: SongGroup | undefined = source.getData(g);
      if (group === undefined) {
        continue;
      }
      const songs: Song[] = group.songs;
      for (let i = 0; i < songs.length; i++) {
        if (songs[i].id === currentId) {
          const groupKey: string = group.key;
          this.host.openGroup(group);
          this.delayedUiTasks.schedule(() => {
            const index: number = this.detailSongIndex(currentId);
            if (index >= 0) {
              this.scrollDetailToSong(mode, index);
            } else if (isGroupDetailIn(this.state, mode) && this.state.selectedGroupKeys[mode] === groupKey) {
              this.reportLocateFailure('current_song_not_in_list');
            }
          }, DETAIL_SCROLL_DELAY_MS);
          return;
        }
      }
    }
    this.reportLocateFailure('current_song_not_in_list');
  }

  /** 歌单页定位：切到包含当前歌曲的歌单并居中；不在任何歌单内时提示。*/
  private locateInPlaylists(): void {
    const songId: string = this.currentSongId();
    let target: Playlist | undefined = undefined;
    for (let i = 0; i < this.vm.playlists.length; i++) {
      const playlist: Playlist = this.vm.playlists[i];
      if (playlist.songIds.indexOf(songId) >= 0) {
        target = playlist;
        break;
      }
    }
    if (target === undefined) {
      this.reportLocateFailure('current_song_not_in_any_playlist');
      return;
    }
    const targetId: string = target.id;
    if (this.state.selectedPlaylistId === targetId) {
      const index: number = this.detailSongIndex(songId);
      if (index >= 0) {
        this.scrollPlaylistSong(index);
      } else {
        this.reportLocateFailure('current_song_not_in_list');
      }
      return;
    }
    this.host.openPlaylist(targetId);
    this.delayedUiTasks.schedule(() => {
      const index: number = this.detailSongIndex(songId);
      if (index >= 0) {
        this.scrollPlaylistSong(index);
      } else if (isPlaylistDetailIn(this.state, this.state.viewMode) && this.state.selectedPlaylistId === targetId) {
        this.reportLocateFailure('current_song_not_in_list');
      }
    }, DETAIL_SCROLL_DELAY_MS);
  }

  private scrollPlaylistSong(index: number): void {
    this.scrollDetailToSong(LibraryView.PLAYLISTS, index);
  }

  private detailSongIndex(songId: string): number {
    const songs: Song[] = this.detailSongs();
    for (let i = 0; i < songs.length; i++) {
      if (songs[i].id === songId) {
        return i;
      }
    }
    return -1;
  }

  private scrollDetailToSong(mode: number, index: number): void {
    this.locateScrollTo(this.targets.detailScrollers[mode], index, this.detailVisibleFirst[mode],
      this.detailVisibleLast[mode], this.detailSongs().length);
  }

  /**
   * 定位滚动并居中。smooth 的 scrollToIndex 会加载并布局动画经过的每一项，
   * 远距离时先无动画跳到目标附近，等一次布局后再平滑居中，动画最多经过约一屏多。
   */
  private locateScrollTo(scroller: Scroller, target: number, first: number, last: number,
    total: number): void {
    const token: number = ++this.locateScrollToken;
    const plan: LocateScrollPlan = planLocateScroll(target, first, last, total);
    if (plan.preJumpIndex < 0) {
      this.smoothCenterTo(scroller, target);
      return;
    }
    try {
      scroller.scrollToIndex(plan.preJumpIndex, false,
        plan.preJumpAlignEnd ? ScrollAlign.END : ScrollAlign.START);
    } catch (err) { // silent-ok: 预跳转失败时仍尝试平滑居中
    }
    this.delayedUiTasks.schedule(() => {
      if (token !== this.locateScrollToken) {
        return;
      }
      this.smoothCenterTo(scroller, target);
    }, LOCATE_SMOOTH_AFTER_JUMP_MS);
  }

  private smoothCenterTo(scroller: Scroller, target: number): void {
    try {
      scroller.scrollToIndex(target, true, ScrollAlign.CENTER);
    } catch (err) { // silent-ok: 列表未就绪时定位失败，保持当前滚动位置
    }
  }

  /** 打开二级页时让详情列表从顶部开始，不继承上一次详情的滚动位置。*/
  resetDetailScroll(mode: number): void {
    try {
      this.targets.detailScrollers[mode].scrollToIndex(0, false);
    } catch (err) { // silent-ok: 二级页重置滚动失败不影响内容展示
    }
  }

  /** 歌曲/歌单/分组页及 NAS 目录详情提供定位按钮。*/
  private canLocateCurrent(): boolean {
    if (!this.hasCurrent() || this.selection.manageMode) {
      return false;
    }
    if (this.vm.isOnlinePlayback()) {
      const song: Song | undefined = this.vm.currentSong();
      return this.state.viewMode === LibraryView.NAS &&
        isDetailViewIn(this.state, LibraryView.NAS) &&
        song !== undefined && song.onlineOnly &&
        song.remoteConnectionId === this.vm.nasImporter.activeConnectionId;
    }
    return this.state.viewMode === LibraryView.SONGS || this.state.viewMode === LibraryView.PLAYLISTS ||
      this.state.viewMode === LibraryView.FOLDERS || this.state.viewMode === LibraryView.ARTISTS ||
      this.state.viewMode === LibraryView.ALBUMS;
  }

  canShowLocateButton(): boolean {
    // 所有半模态打开期间保持定位按钮挂载，由系统弹层覆盖；
    // 关闭后直接恢复原位置，避免重新挂载时再次读取坐标造成重绘。
    return !this.host.isCompactScreen() && this.canLocateCurrent();
  }

  // ---------------- 当前列表（管理态滚动保存/恢复） ----------------

  activeListScroller(): Scroller {
    if ((this.state.viewMode === LibraryView.PLAYLISTS && isPlaylistDetailIn(this.state, this.state.viewMode)) ||
      isGroupDetailIn(this.state, this.state.viewMode)) {
      return this.targets.detailScrollers[this.state.viewMode];
    }
    return this.targets.pageScrollers[this.state.viewMode];
  }

  activeListFirstIndex(): number {
    if ((this.state.viewMode === LibraryView.PLAYLISTS && isPlaylistDetailIn(this.state, this.state.viewMode)) ||
      isGroupDetailIn(this.state, this.state.viewMode)) {
      return this.detailVisibleFirst[this.state.viewMode];
    }
    if (this.state.viewMode === LibraryView.SONGS) {
      return this.songsVisibleFirst;
    }
    return this.rootVisibleFirst[this.state.viewMode];
  }
}
