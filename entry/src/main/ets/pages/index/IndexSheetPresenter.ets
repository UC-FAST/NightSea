import { COMPACT_SHEET_MIN_HEIGHT, COMPACT_SHEET_TOP_RESERVE } from '../../common/library/LibraryConstants';
import { LyricsSubmenu, SheetKind } from '../../common/library/LibraryTypes';
import { Theme } from '../../common/Theme';
import { SheetSession } from './sheets/SheetSession';

export interface IndexSheetPresenterHost {
  getSheet: () => SheetSession;
  setPickerRenamingId: (id: string) => void;
  getPickerPlaylistNameParent: () => SheetKind;
  setPickerPlaylistNameParent: (kind: SheetKind) => void;
  setPickerPendingAddSongs: (value: boolean) => void;
  setPickerPlaylistNameDraft: (name: string) => void;
  cancelPlaylistNameSheet: () => void;
  isLandscape: () => boolean;
  isCompactScreen: () => boolean;
  isCompactWide: () => boolean;
  getLayoutWidthVp: () => number;
  getLayoutHeightVp: () => number;
  getSafeTop: () => number;
  resetKeyboard: () => void;
  isSettingsPanelOpen: () => boolean;
  /** 设置二级面板内部回退；true 表示已消费返回，不要关闭设置面板。 */
  handleSettingsPanelBack: () => boolean;
  closeSettingsPanel: () => void;
  resetSettingsPanel: () => void;
  handleNasConnectionsBack: () => boolean;
  /** 上传到 NAS 面板内部回退；true 表示已消费返回。 */
  handleNasUploadBack: () => boolean;
}

/**
 * Index 底部弹层的尺寸/关闭/返回手势策略。
 *
 * 只读取 SheetSession 与 PlaylistPickerController，不持有 UI 状态；
 * 把“弹层打开时怎么算高度、返回键退到哪一级”从 Index 的 build 里拆出来。
 */
export class IndexSheetPresenter {
  private host: IndexSheetPresenterHost;

  constructor(host: IndexSheetPresenterHost) {
    this.host = host;
  }

  isAnySheetOpen(): boolean {
    return this.host.getSheet().active !== SheetKind.NONE;
  }

  sheetWidth(): Dimension {
    if (!this.host.isLandscape()) {
      return '100%';
    }
    const width: number = this.host.getLayoutWidthVp();
    return Math.min(Theme.SHEET_MAX_WIDTH, Math.max(0, width - Theme.SHEET_SIDE_GAP * 2));
  }

  sheetDetents(): [(SheetSize | Length), (SheetSize | Length)?, (SheetSize | Length)?] {
    return [this.sheetHeight()];
  }

  sheetKeyboardAvoidMode(): SheetKeyboardAvoidMode {
    const active: SheetKind = this.host.getSheet().active;
    if (active === SheetKind.NAS_CONNECTIONS || active === SheetKind.NAS_UPLOAD) {
      return SheetKeyboardAvoidMode.NONE;
    }
    return SheetKeyboardAvoidMode.TRANSLATE_AND_SCROLL;
  }

  sheetHeight(): SheetSize | Length {
    const sheet: SheetSession = this.host.getSheet();
    if (sheet.active === SheetKind.NAS_CONNECTIONS || sheet.active === SheetKind.SYNC_FOLDERS) {
      return SheetSize.LARGE;
    }
    if (sheet.active === SheetKind.EDIT_PLAYLIST) {
      return SheetSize.LARGE;
    }
    if (sheet.active === SheetKind.SETTINGS) {
      return SheetSize.LARGE;
    }
    if (sheet.active === SheetKind.LYRICS_APPLY) {
      return SheetSize.LARGE;
    }
    if (sheet.active === SheetKind.UPLOAD_TARGET || sheet.active === SheetKind.NAS_UPLOAD) {
      return SheetSize.FIT_CONTENT;
    }
    if (sheet.active === SheetKind.GROUP_SONGS) {
      return SheetSize.MEDIUM;
    }
    if (this.host.isCompactWide() &&
      (sheet.active === SheetKind.SONG_ACTIONS || sheet.active === SheetKind.SONG_INFO)) {
      return Math.max(COMPACT_SHEET_MIN_HEIGHT,
        this.host.getLayoutHeightVp() - this.host.getSafeTop() - COMPACT_SHEET_TOP_RESERVE);
    }
    if (this.host.isCompactWide() && sheet.active === SheetKind.PLAYLIST_PICKER) {
      return SheetSize.LARGE;
    }
    if (this.host.isCompactScreen()) {
      if (sheet.active === SheetKind.PLAYLIST_PICKER || sheet.active === SheetKind.QUEUE) {
        return SheetSize.LARGE;
      }
      if (sheet.active === SheetKind.SONG_ACTIONS || sheet.active === SheetKind.SONG_INFO) {
        return Math.max(200, this.host.getLayoutHeightVp() - this.host.getSafeTop() - 8);
      }
      return SheetSize.FIT_CONTENT;
    }
    if (sheet.active === SheetKind.QUEUE || sheet.active === SheetKind.PLAYLIST_NAME ||
      sheet.active === SheetKind.IMPORT || sheet.active === SheetKind.SONG_ACTIONS ||
      sheet.active === SheetKind.SONG_INFO || sheet.active === SheetKind.SONG_META ||
      sheet.active === SheetKind.SORT || sheet.active === SheetKind.PLAYLIST_SORT ||
      sheet.active === SheetKind.SPEED) {
      return SheetSize.FIT_CONTENT;
    }
    return SheetSize.MEDIUM;
  }

  resetSheetUiState(): void {
    const sheet: SheetSession = this.host.getSheet();
    sheet.clearAfterDismiss();
    this.host.setPickerRenamingId('');
    this.host.setPickerPlaylistNameParent(SheetKind.NONE);
    this.host.setPickerPendingAddSongs(false);
    this.host.setPickerPlaylistNameDraft('');
    this.host.resetSettingsPanel();
    this.host.resetKeyboard();
  }

  /** 返回手势/下拉关闭：先处理二级弹层回退，再真正 dismiss。 */
  handleWillDismiss(action: DismissSheetAction): void {
    const sheet: SheetSession = this.host.getSheet();
    if (sheet.active === SheetKind.SETTINGS && action.reason === DismissReason.PRESS_BACK &&
      this.host.isSettingsPanelOpen()) {
      if (this.host.handleSettingsPanelBack()) {
        return;
      }
      this.host.closeSettingsPanel();
      return;
    }
    // 从「添加到歌单」进入新建面板：关闭时先回到选择面板。
    if (sheet.active === SheetKind.PLAYLIST_NAME && this.host.getPickerPlaylistNameParent() !== SheetKind.NONE) {
      this.host.cancelPlaylistNameSheet();
      return;
    }
    // 返回手势：歌词二级菜单回到歌曲操作面板；歌单选择/歌曲信息回到上一级菜单。
    if (action.reason === DismissReason.PRESS_BACK) {
      if (sheet.active === SheetKind.NAS_CONNECTIONS && this.host.handleNasConnectionsBack()) {
        return;
      }
      if (sheet.active === SheetKind.NAS_UPLOAD && this.host.handleNasUploadBack()) {
        return;
      }
      if (sheet.active === SheetKind.GROUP_SONGS && sheet.parent === SheetKind.SONG_META) {
        sheet.back();
        return;
      }
      if (sheet.active === SheetKind.SONG_ACTIONS && sheet.lyricsMenu) {
        if (sheet.lyricsSubmenu !== LyricsSubmenu.NONE) {
          sheet.lyricsSubmenu = LyricsSubmenu.NONE;
          return;
        }
        if (sheet.lyricsMenuStandalone) {
          sheet.beginDismiss();
          action.dismiss();
          return;
        }
        sheet.lyricsMenu = false;
        sheet.lyricsSourceLoading = '';
        return;
      }
      if (sheet.parent === SheetKind.SONG_ACTIONS &&
        (sheet.active === SheetKind.SONG_INFO || sheet.active === SheetKind.PLAYLIST_PICKER)) {
        sheet.lyricsMenu = false;
        sheet.show(SheetKind.SONG_ACTIONS, SheetKind.NONE);
        return;
      }
    }
    sheet.beginDismiss();
    action.dismiss();
  }
}
