import { TimerBag } from '../../common/TimerBag';
import { LibraryView, LyricsSubmenu, SheetKind } from '../../common/library/LibraryTypes';
import { filterSongs, groupKeyOfSong } from '../../common/library/LibraryData';
import { Song } from '../../model/Song';
import { isNasUploadableSong } from '../../service/webdav/WebDavUploadRules';
import { PlayerViewModel } from '../../viewmodel/PlayerViewModel';
import { LibrarySelection } from '../../viewmodel/LibrarySelection';
import { PlaylistPickerController } from '../../viewmodel/controllers/PlaylistPickerController';
import { SettingsPageController } from '../settings/SettingsPageController';
import { SheetDismissResult, SheetSession } from './sheets/SheetSession';
import { IndexSheetPresenter } from './IndexSheetPresenter';
import { SongActionController } from './SongActionController';

export interface IndexSheetRouterHost {
  syncSources: () => void;
  syncVisibleItemStates: () => void;
  ensureGroupDetailValid: () => void;
  refreshBlockedSources: () => void;
  refreshNasTabsAfterConnectionsChanged: () => void;
  downloadNasSong: (song: Song) => void;
}

/**
 * Index 的半模态/面板路由：打开/关闭/返回、设置面板、外部歌词、播放页菜单、
 * 「专辑与歌手」菜单，以及曲库变化后弹层持有歌曲引用的刷新。
 */
export class IndexSheetRouter {
  /** 外部打开的 .lrc：已处理序号，避免冷启动与前后台重复弹层。 */
  private handledExternalLyricsSeq: number = 0;
  private readonly vm: PlayerViewModel;
  private readonly sheet: SheetSession;
  private readonly selection: LibrarySelection;
  private readonly picker: PlaylistPickerController;
  private readonly settingsController: SettingsPageController;
  private readonly songActions: SongActionController;
  private readonly sheetPresenter: IndexSheetPresenter;
  private readonly delayedUiTasks: TimerBag;
  private readonly host: IndexSheetRouterHost;

  constructor(vm: PlayerViewModel, sheet: SheetSession, selection: LibrarySelection,
    picker: PlaylistPickerController, settingsController: SettingsPageController,
    songActions: SongActionController, sheetPresenter: IndexSheetPresenter, delayedUiTasks: TimerBag,
    host: IndexSheetRouterHost) {
    this.vm = vm;
    this.sheet = sheet;
    this.selection = selection;
    this.picker = picker;
    this.settingsController = settingsController;
    this.songActions = songActions;
    this.sheetPresenter = sheetPresenter;
    this.delayedUiTasks = delayedUiTasks;
    this.host = host;
  }

  /** 简单顶层面板：关闭动画期间自动排队，结束后再打开。 */
  requestShowSheet(kind: SheetKind, parent: SheetKind = SheetKind.NONE): void {
    this.sheet.requestOpen(() => {
      this.sheet.show(kind, parent);
    });
  }

  openSettings(): void {
    this.sheet.requestOpen(() => {
      this.settingsController.reset();
      this.sheet.show(SheetKind.SETTINGS, SheetKind.NONE);
    });
  }

  closeSettings(): void {
    this.sheet.close();
    this.settingsController.reset();
    this.vm.nasImporter.refreshConnections();
    this.host.ensureGroupDetailValid();
    this.host.syncSources();
    this.host.syncVisibleItemStates();
    this.host.refreshNasTabsAfterConnectionsChanged();
  }

  /** 管理栏「添加到歌单」：用当前选中歌曲打开歌单选择面板。 */
  openAddSelectedToPlaylist(): void {
    this.sheet.requestOpen(() => {
      this.picker.pickerSongIds = this.selection.selectedIds.slice();
      this.sheet.show(SheetKind.PLAYLIST_PICKER, SheetKind.NONE);
    });
  }

  /** 管理栏「上传」：打开半模态目标菜单，行可用状态使用打开瞬间的选中项快照。 */
  openUploadTargets(cloudEnabled: boolean, nasEnabled: boolean): void {
    this.sheet.requestOpen(() => {
      this.sheet.uploadMenuCloudEnabled = cloudEnabled;
      this.sheet.uploadMenuNasEnabled = nasEnabled;
      this.sheet.uploadMenuSongId = '';
      this.sheet.show(SheetKind.UPLOAD_OPTIONS, SheetKind.NONE);
    });
  }

  /** 返回手势的弹层部分：任一半模态打开时消费返回并返回 true；无弹层时返回 false。 */
  handleBack(): boolean {
    if (this.sheet.active === SheetKind.SETTINGS) {
      if (this.settingsController.back()) {
        return true;
      }
      this.closeSettings();
      return true;
    }
    if (this.sheet.active === SheetKind.CREATE) {
      this.picker.cancelCreateSheet();
      return true;
    }
    if (this.sheet.active === SheetKind.SONG_ACTIONS) {
      if (this.sheet.lyricsMenu) {
        if (this.sheet.lyricsSubmenu !== LyricsSubmenu.NONE) {
          this.sheet.lyricsSubmenu = LyricsSubmenu.NONE;
          return true;
        }
        if (this.sheet.lyricsMenuStandalone) {
          this.sheet.close();
        }
        this.sheet.lyricsMenuStandalone = false;
        this.sheet.lyricsMenu = false;
        this.sheet.lyricsSubmenu = LyricsSubmenu.NONE;
        this.sheet.lyricsSourceLoading = '';
        return true;
      }
      this.sheet.close();
      return true;
    }
    if (this.sheet.active !== SheetKind.NONE) {
      const parent: SheetKind = this.sheet.parent;
      this.sheet.parent = SheetKind.NONE;
      if (parent === SheetKind.NONE) {
        this.sheet.close();
      } else {
        this.sheet.show(parent, SheetKind.NONE);
      }
      return true;
    }
    return false;
  }

  /** bindSheet onDisappear：完成关闭会话并按关闭的面板类型收尾，必要时打开排队的下一个面板。 */
  onSheetDisappear(): void {
    const result: SheetDismissResult = this.sheet.finishDismiss();
    this.sheetPresenter.closeAllSheets();
    if (result.closedKind === SheetKind.EDIT_PLAYLIST) {
      this.picker.closeSongPicker();
    }
    if (result.closedKind === SheetKind.SETTINGS) {
      this.host.refreshBlockedSources();
    }
    if (result.closedKind === SheetKind.WEBDAV_IMPORT) {
      this.vm.webdavImporter.cancel();
      this.vm.nasImporter.refreshConnections();
      this.host.refreshNasTabsAfterConnectionsChanged();
    }
    if (result.closedKind === SheetKind.UPLOAD_OPTIONS) {
      this.sheet.uploadMenuSongId = '';
    }
    if (result.closedKind === SheetKind.NAS_UPLOAD) {
      this.sheet.uploadSongIds = [];
      this.sheet.uploadTargetConnectionId = '';
    }
    const reopen: (() => void) | undefined = result.reopenAction;
    if (reopen !== undefined) {
      this.delayedUiTasks.schedule(reopen, 0);
    }
  }

  /** 接续打开播放页前收起覆盖层：设置页关闭时与返回键路径一致地刷新屏蔽名单缓存，根层底部面板一并关闭。*/
  dismissOverlaysForPlayerOpen(): void {
    if (this.sheet.active !== SheetKind.NONE) {
      this.sheet.close();
    }
  }

  /** 外部 .lrc：收起旧弹层并打开歌曲选择面板；冷启动由 aboutToAppear/onPageShow 主动补一次。 */
  openExternalLyricsPicker(): void {
    const seq: number = this.vm.externalLyricsSeq;
    if (seq <= 0 || seq === this.handledExternalLyricsSeq) {
      return;
    }
    this.handledExternalLyricsSeq = seq;
    const uri: string = this.vm.externalLyricsUri;
    const fileName: string = this.vm.externalLyricsFileName;
    if (uri.length === 0) {
      return;
    }
    this.vm.clearExternalLyrics();
    const open = (): void => {
      this.sheet.lyricsApplyUri = uri;
      this.sheet.lyricsApplyFileName = fileName;
      this.sheet.show(SheetKind.LYRICS_APPLY, SheetKind.NONE);
    };
    if (this.sheet.active === SheetKind.LYRICS_APPLY) {
      open();
      return;
    }
    if (this.sheet.active !== SheetKind.NONE) {
      this.sheet.close();
    }
    this.sheet.requestOpen(open);
  }

  // ---------------- 播放页菜单 ----------------

  openLyricsMenuFromLyricsPage(): void {
    const song: Song | undefined = this.vm.currentSong();
    if (song === undefined) {
      return;
    }
    this.sheet.requestOpen(() => {
      this.sheet.lyricsSubmenu = LyricsSubmenu.NONE;
      this.sheet.lyricsMenuStandalone = true;
      this.vm.ensureDesktopLyricSupport();
      this.songActions.openLyricsMenu(song);
    });
  }

  /** 播放页点击歌名/歌手：打开“专辑与歌手”入口菜单。 */
  openSongMetaFromPlayer(): void {
    const song: Song | undefined = this.vm.currentSong();
    if (song === undefined || song.onlineOnly) {
      return;
    }
    this.sheet.requestOpen(() => {
      this.sheet.metaSong = song;
      this.sheet.metaAlbumKey = groupKeyOfSong(song, LibraryView.ALBUMS);
      this.sheet.metaArtistKey = groupKeyOfSong(song, LibraryView.ARTISTS);
      this.sheet.metaAlbumCount = this.groupSongCount(LibraryView.ALBUMS, this.sheet.metaAlbumKey);
      this.sheet.metaArtistCount = this.groupSongCount(LibraryView.ARTISTS, this.sheet.metaArtistKey);
      this.sheet.metaGroupMode = -1;
      this.sheet.metaGroupKey = '';
      this.sheet.show(SheetKind.SONG_META, SheetKind.NONE);
    });
  }

  private preparePlayerMenuAction(): Song | undefined {
    const song: Song | undefined = this.vm.currentSong();
    if (song === undefined || song.onlineOnly) {
      return undefined;
    }
    this.sheet.actionSong = song;
    this.sheet.lyricsMenu = false;
    this.sheet.actionPlaylistId = '';
    this.sheet.parent = SheetKind.NONE;
    return song;
  }

  openPlayerMenuPlaylist(): void {
    const song: Song | undefined = this.preparePlayerMenuAction();
    if (song === undefined) {
      return;
    }
    this.sheet.requestOpen(() => {
      this.picker.pickerSongIds = [song.id];
      this.sheet.show(SheetKind.PLAYLIST_PICKER, SheetKind.NONE);
    });
  }

  sharePlayerMenuSong(): void {
    if (this.preparePlayerMenuAction() === undefined) {
      return;
    }
    this.songActions.share();
  }

  uploadPlayerMenuSong(): void {
    if (this.preparePlayerMenuAction() === undefined) {
      return;
    }
    this.songActions.uploadCloud();
  }

  /** 播放页/歌词页更多菜单：打开上传到 NAS 面板并带入当前歌曲。 */
  uploadPlayerMenuNasSong(): void {
    const song: Song | undefined = this.preparePlayerMenuAction();
    if (song === undefined || !isNasUploadableSong(song)) {
      return;
    }
    this.sheet.uploadSongIds = [song.id];
    this.sheet.uploadTargetConnectionId = '';
    this.requestShowSheet(SheetKind.NAS_UPLOAD);
  }

  /** 播放页/歌词页更多菜单：云端与 NAS 皆可上传时打开上传目标菜单。 */
  uploadPlayerMenuTargets(cloudEnabled: boolean, nasEnabled: boolean): void {
    const song: Song | undefined = this.preparePlayerMenuAction();
    if (song === undefined) {
      return;
    }
    this.sheet.requestOpen(() => {
      this.sheet.uploadMenuCloudEnabled = cloudEnabled;
      this.sheet.uploadMenuNasEnabled = nasEnabled;
      this.sheet.uploadMenuSongId = song.id;
      this.sheet.show(SheetKind.UPLOAD_OPTIONS, SheetKind.NONE);
    });
  }

  openPlayerMenuInfo(): void {
    const song: Song | undefined = this.preparePlayerMenuAction();
    if (song === undefined) {
      return;
    }
    this.sheet.requestOpen(() => {
      this.sheet.infoSong = song;
      this.sheet.show(SheetKind.SONG_INFO, SheetKind.NONE);
    });
  }

  /** 播放页在线菜单：下载当前 NAS 歌曲并导入本地曲库。 */
  downloadPlayerMenuOnlineSong(): void {
    const song: Song | undefined = this.vm.currentSong();
    if (song === undefined || !song.onlineOnly) {
      return;
    }
    this.host.downloadNasSong(song);
  }

  /** 播放页在线菜单：打开在线歌曲信息（不经过本地歌曲动作菜单）。 */
  openPlayerMenuOnlineInfo(): void {
    const song: Song | undefined = this.vm.currentSong();
    if (song === undefined || !song.onlineOnly) {
      return;
    }
    this.sheet.requestOpen(() => {
      this.sheet.infoSong = song;
      this.sheet.show(SheetKind.SONG_INFO, SheetKind.NONE);
    });
  }

  // ---------------- 专辑与歌手菜单 ----------------

  /** 菜单内选择专辑/歌手：在同一半模态内进入歌曲列表。 */
  openMetaGroup(mode: number, key: string): void {
    if (key.length === 0 || this.groupSongCount(mode, key) === 0) {
      return;
    }
    this.sheet.requestOpen(() => {
      this.sheet.metaGroupMode = mode;
      this.sheet.metaGroupKey = key;
      this.sheet.show(SheetKind.GROUP_SONGS, SheetKind.SONG_META);
    });
  }

  /** 菜单统计与列表共用的可见歌曲源：排除屏蔽；云同步不可用时隐藏 cloudOnly。 */
  private visibleGroupSongs(): Song[] {
    let songs: Song[] = filterSongs(this.vm.songs, '', this.vm.blockedIds);
    if (!this.vm.cloudSourceFilterAvailable) {
      songs = songs.filter((song: Song): boolean => !song.cloudOnly);
    }
    return songs;
  }

  private groupSongCount(mode: number, key: string): number {
    if (key.length === 0) {
      return 0;
    }
    const songs: Song[] = this.visibleGroupSongs();
    let count: number = 0;
    for (let i = 0; i < songs.length; i++) {
      if (groupKeyOfSong(songs[i], mode) === key) {
        count++;
      }
    }
    return count;
  }

  /** 二级菜单歌曲列表：仅当前模式匹配的歌曲，按当前库排序。 */
  metaGroupSongs(): Song[] {
    if (this.sheet.active !== SheetKind.GROUP_SONGS || this.sheet.metaGroupKey.length === 0) {
      return [];
    }
    const mode: number = this.sheet.metaGroupMode;
    if (mode !== LibraryView.ARTISTS && mode !== LibraryView.ALBUMS) {
      return [];
    }
    const songs: Song[] = this.visibleGroupSongs();
    const matched: Song[] = [];
    for (let i = 0; i < songs.length; i++) {
      if (groupKeyOfSong(songs[i], mode) === this.sheet.metaGroupKey) {
        matched.push(songs[i]);
      }
    }
    return this.vm.sortSongList(matched, this.vm.sortMode, this.vm.sortAscending);
  }

  // ---------------- 曲库变化后的引用刷新 ----------------

  /** 曲库变化后刷新菜单冻结歌曲的引用与分组统计。 */
  refreshMetaSongReference(): void {
    const metaSong: Song | undefined = this.sheet.metaSong;
    if (metaSong === undefined) {
      return;
    }
    const live: Song | undefined = this.vm.songById(metaSong.id);
    if (live === undefined) {
      if (this.sheet.active === SheetKind.SONG_META ||
        this.sheet.active === SheetKind.GROUP_SONGS) {
        this.sheet.close();
      }
      return;
    }
    this.sheet.metaSong = live;
    this.sheet.metaAlbumKey = groupKeyOfSong(live, LibraryView.ALBUMS);
    this.sheet.metaArtistKey = groupKeyOfSong(live, LibraryView.ARTISTS);
    this.sheet.metaAlbumCount = this.groupSongCount(LibraryView.ALBUMS, this.sheet.metaAlbumKey);
    this.sheet.metaArtistCount = this.groupSongCount(LibraryView.ARTISTS, this.sheet.metaArtistKey);
  }

  /** 曲库变化后把操作面板/歌曲信息持有的 Song 换成曲库中的最新对象。*/
  refreshSongReferences(): void {
    if (this.sheet.actionSong !== undefined) {
      const liveAction: Song | undefined = this.vm.songById(this.sheet.actionSong.id);
      if (liveAction !== undefined) {
        this.sheet.actionSong = liveAction;
      }
    }
    this.refreshMetaSongReference();
    if (this.sheet.infoSong.id.length === 0) {
      return;
    }
    const liveInfo: Song | undefined = this.vm.songById(this.sheet.infoSong.id);
    if (liveInfo !== undefined) {
      this.sheet.infoSong = liveInfo;
      return;
    }
    // 歌曲已被同步删除：关闭歌曲信息面板，避免继续展示已删除对象。
    if (this.sheet.active === SheetKind.SONG_INFO) {
      this.sheet.close();
    }
  }
}
