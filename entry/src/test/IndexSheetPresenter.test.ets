import { describe, expect, it } from '@ohos/hypium';
import { Theme } from '../main/ets/common/Theme';
import { COMPACT_SHEET_MIN_HEIGHT, COMPACT_SHEET_TOP_RESERVE } from '../main/ets/common/library/LibraryConstants';
import { LyricsSubmenu, SheetKind } from '../main/ets/common/library/LibraryTypes';
import { IndexSheetPresenter, IndexSheetPresenterHost } from '../main/ets/pages/index/IndexSheetPresenter';
import { SheetSession } from '../main/ets/pages/index/sheets/SheetSession';

class SheetPresenterState {
  sheet: SheetSession = new SheetSession();
  renamingId: string = '';
  playlistNameParent: SheetKind = SheetKind.NONE;
  pendingAddSongs: boolean = false;
  playlistNameDraft: string = '';
  landscape: boolean = false;
  compactScreen: boolean = false;
  compactWide: boolean = false;
  width: number = 1000;
  height: number = 600;
  safeTop: number = 44;
  resetKeyboardCalls: number = 0;
  cancelCalls: number = 0;
  settingsPanelOpen: boolean = false;
  settingsPanelBack: boolean = false;
  closeSettingsPanelCalls: number = 0;
}

function buildHost(state: SheetPresenterState): IndexSheetPresenterHost {
  const host: IndexSheetPresenterHost = {
    getSheet: (): SheetSession => state.sheet,
    setPickerRenamingId: (id: string): void => {
      state.renamingId = id;
    },
    getPickerPlaylistNameParent: (): SheetKind => state.playlistNameParent,
    setPickerPlaylistNameParent: (kind: SheetKind): void => {
      state.playlistNameParent = kind;
    },
    setPickerPendingAddSongs: (value: boolean): void => {
      state.pendingAddSongs = value;
    },
    setPickerPlaylistNameDraft: (name: string): void => {
      state.playlistNameDraft = name;
    },
    cancelPlaylistNameSheet: (): void => {
      state.cancelCalls++;
    },
    isLandscape: (): boolean => state.landscape,
    isCompactScreen: (): boolean => state.compactScreen,
    isCompactWide: (): boolean => state.compactWide,
    getLayoutWidthVp: (): number => state.width,
    getLayoutHeightVp: (): number => state.height,
    getSafeTop: (): number => state.safeTop,
    resetKeyboard: (): void => {
      state.resetKeyboardCalls++;
    },
    isSettingsPanelOpen: (): boolean => state.settingsPanelOpen,
    handleSettingsPanelBack: (): boolean => state.settingsPanelBack,
    closeSettingsPanel: (): void => {
      state.closeSettingsPanelCalls++;
    },
    resetSettingsPanel: (): void => {
    },
    handleNasConnectionsBack: (): boolean => false,
    handleNasUploadBack: (): boolean => false
  };
  return host;
}

function makeAction(reason: DismissReason, dismissed: boolean[]): DismissSheetAction {
  const action: DismissSheetAction = {
    reason: reason,
    dismiss: (): void => {
      dismissed[0] = true;
    }
  };
  return action;
}

export default function indexSheetPresenterTest() {
  describe('IndexSheetPresenter', () => {
    it('detects_open_sheet', 0, () => {
      const state: SheetPresenterState = new SheetPresenterState();
      const presenter: IndexSheetPresenter = new IndexSheetPresenter(buildHost(state));
      expect(presenter.isAnySheetOpen()).assertFalse();
      state.sheet.active = SheetKind.QUEUE;
      expect(presenter.isAnySheetOpen()).assertTrue();
    });

    it('computes_width_and_height_branches', 0, () => {
      const state: SheetPresenterState = new SheetPresenterState();
      const presenter: IndexSheetPresenter = new IndexSheetPresenter(buildHost(state));
      expect(presenter.sheetWidth()).assertEqual('100%');
      state.landscape = true;
      expect(presenter.sheetWidth()).assertEqual(Theme.SHEET_MAX_WIDTH);

      state.compactWide = true;
      state.sheet.active = SheetKind.SONG_ACTIONS;
      expect(presenter.sheetHeight()).assertEqual(
        Math.max(COMPACT_SHEET_MIN_HEIGHT, state.height - state.safeTop - COMPACT_SHEET_TOP_RESERVE));
      state.sheet.active = SheetKind.PLAYLIST_PICKER;
      expect(presenter.sheetHeight()).assertEqual(SheetSize.LARGE);
      state.sheet.active = SheetKind.NAS_UPLOAD;
      expect(presenter.sheetHeight()).assertEqual(SheetSize.FIT_CONTENT);
      expect(presenter.sheetKeyboardAvoidMode()).assertEqual(SheetKeyboardAvoidMode.NONE);

      state.compactWide = false;
      state.compactScreen = true;
      state.sheet.active = SheetKind.QUEUE;
      expect(presenter.sheetHeight()).assertEqual(SheetSize.LARGE);
      state.sheet.active = SheetKind.SONG_INFO;
      expect(presenter.sheetHeight()).assertEqual(Math.max(200, state.height - state.safeTop - 8));
      state.sheet.active = SheetKind.IMPORT;
      expect(presenter.sheetHeight()).assertEqual(SheetSize.FIT_CONTENT);
      state.sheet.active = SheetKind.SYNC_FOLDERS;
      expect(presenter.sheetHeight()).assertEqual(SheetSize.LARGE);

      state.compactScreen = false;
      state.sheet.active = SheetKind.QUEUE;
      expect(presenter.sheetHeight()).assertEqual(SheetSize.FIT_CONTENT);
      state.sheet.active = SheetKind.PLAYLIST_PICKER;
      expect(presenter.sheetHeight()).assertEqual(SheetSize.MEDIUM);
      state.sheet.active = SheetKind.LYRICS_APPLY;
      expect(presenter.sheetHeight()).assertEqual(SheetSize.LARGE);
      state.sheet.active = SheetKind.SONG_META;
      expect(presenter.sheetHeight()).assertEqual(SheetSize.FIT_CONTENT);
      state.sheet.active = SheetKind.GROUP_SONGS;
      expect(presenter.sheetHeight()).assertEqual(SheetSize.MEDIUM);
      state.sheet.active = SheetKind.UPLOAD_TARGET;
      expect(presenter.sheetHeight()).assertEqual(SheetSize.FIT_CONTENT);
      state.sheet.active = SheetKind.NAS_UPLOAD;
      expect(presenter.sheetHeight()).assertEqual(SheetSize.FIT_CONTENT);
      expect(presenter.sheetDetents().length).assertEqual(1);
    });

    it('closes_all_sheets_and_clears_picker', 0, () => {
      const state: SheetPresenterState = new SheetPresenterState();
      const presenter: IndexSheetPresenter = new IndexSheetPresenter(buildHost(state));
      state.sheet.active = SheetKind.SONG_INFO;
      state.sheet.parent = SheetKind.SONG_ACTIONS;
      state.sheet.lyricsMenu = true;
      state.sheet.lyricsSubmenu = LyricsSubmenu.SOURCES;
      state.renamingId = 'p1';
      state.playlistNameParent = SheetKind.PLAYLIST_PICKER;
      state.pendingAddSongs = true;
      state.playlistNameDraft = 'name';
      presenter.resetSheetUiState();
      expect(state.sheet.active).assertEqual(SheetKind.NONE);
      expect(state.sheet.parent).assertEqual(SheetKind.NONE);
      expect(state.sheet.lyricsMenu).assertFalse();
      expect(state.sheet.lyricsSubmenu).assertEqual(LyricsSubmenu.NONE);
      expect(state.renamingId).assertEqual('');
      expect(state.playlistNameParent).assertEqual(SheetKind.NONE);
      expect(state.pendingAddSongs).assertFalse();
      expect(state.playlistNameDraft).assertEqual('');
      expect(state.resetKeyboardCalls).assertEqual(1);
    });

    it('handles_settings_nas_back_navigation', 0, () => {
      const state: SheetPresenterState = new SheetPresenterState();
      const presenter: IndexSheetPresenter = new IndexSheetPresenter(buildHost(state));
      const dismissed: boolean[] = [false];

      state.sheet.active = SheetKind.SETTINGS;
      state.settingsPanelOpen = true;
      state.settingsPanelBack = true;
      presenter.handleWillDismiss(makeAction(DismissReason.PRESS_BACK, dismissed));
      expect(dismissed[0]).assertFalse();
      expect(state.closeSettingsPanelCalls).assertEqual(0);

      dismissed[0] = false;
      state.settingsPanelBack = false;
      presenter.handleWillDismiss(makeAction(DismissReason.PRESS_BACK, dismissed));
      expect(dismissed[0]).assertFalse();
      expect(state.closeSettingsPanelCalls).assertEqual(1);
    });

    it('handles_back_navigation_and_dismiss', 0, () => {
      const state: SheetPresenterState = new SheetPresenterState();
      const presenter: IndexSheetPresenter = new IndexSheetPresenter(buildHost(state));
      const dismissed: boolean[] = [false];

      state.sheet.active = SheetKind.PLAYLIST_NAME;
      state.playlistNameParent = SheetKind.PLAYLIST_PICKER;
      presenter.handleWillDismiss(makeAction(DismissReason.PRESS_BACK, dismissed));
      expect(state.cancelCalls).assertEqual(1);
      expect(dismissed[0]).assertFalse();

      dismissed[0] = false;
      state.sheet.active = SheetKind.SONG_ACTIONS;
      state.sheet.lyricsMenu = true;
      state.sheet.lyricsMenuStandalone = false;
      state.sheet.lyricsSubmenu = LyricsSubmenu.OFFSET;
      presenter.handleWillDismiss(makeAction(DismissReason.PRESS_BACK, dismissed));
      expect(state.sheet.lyricsSubmenu).assertEqual(LyricsSubmenu.NONE);
      expect(state.sheet.lyricsMenu).assertTrue();
      expect(dismissed[0]).assertFalse();

      dismissed[0] = false;
      presenter.handleWillDismiss(makeAction(DismissReason.PRESS_BACK, dismissed));
      expect(state.sheet.lyricsMenu).assertFalse();
      expect(dismissed[0]).assertFalse();

      dismissed[0] = false;
      state.sheet.active = SheetKind.SONG_INFO;
      state.sheet.parent = SheetKind.SONG_ACTIONS;
      presenter.handleWillDismiss(makeAction(DismissReason.PRESS_BACK, dismissed));
      expect(state.sheet.active).assertEqual(SheetKind.SONG_ACTIONS);
      expect(state.sheet.parent).assertEqual(SheetKind.NONE);
      expect(dismissed[0]).assertFalse();

      dismissed[0] = false;
      state.sheet.active = SheetKind.QUEUE;
      state.sheet.parent = SheetKind.NONE;
      presenter.handleWillDismiss(makeAction(DismissReason.PRESS_BACK, dismissed));
      expect(dismissed[0]).assertTrue();
    });
  });
}
