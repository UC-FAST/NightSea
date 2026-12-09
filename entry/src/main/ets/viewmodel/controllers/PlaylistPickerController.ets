import { KeyboardAvoidMode, UIContext } from '@kit.ArkUI';
import { I18n } from '../../common/I18n';
import { TOAST_NORMAL_MS } from '../../common/Timing';
import { Playlist, FAVORITE_PLAYLIST_ID } from '../../model/Playlist';
import { Song } from '../../model/Song';
import { SheetKind } from '../../common/library/LibraryTypes';
import { LibrarySelection } from '../LibrarySelection';
import { PlaylistController } from './PlaylistController';

/** 选歌/新建歌单控制器需要宿主提供的 UI 状态口。 */
export interface PlaylistPickerHost {
  getUIContext: () => UIContext;
  getActiveSheet: () => SheetKind;
  requestSheetAction: (action: () => void) => void;
  setActiveSheet: (kind: SheetKind) => void;
  getSheetParent: () => SheetKind;
  setSheetParent: (kind: SheetKind) => void;
  getSelectedPlaylistId: () => string;
  currentPlaylist: () => Playlist | undefined;
  getCurrentQueueSongs: () => Song[];
  toast: (message: string, durationMs?: number) => void;
  clearSearch: () => void;
  setShowSearchBar: (value: boolean) => void;
  exitManage: () => void;
  setKeyboardAvoidMode: (mode: KeyboardAvoidMode) => void;
  getLanguageVersion: () => number;
  getLibraryVersion: () => number;
  getSortMode: () => number;
  getSortAscending: () => boolean;
}

/** 新建/重命名歌单与选歌面板状态机。 */
@ObservedV2
export class PlaylistPickerController {
  @Trace pickerSongIds: string[] = [];
  @Trace pickerSelectedIds: string[] = [];
  @Trace pickerExistingIds: string[] = [];
  @Trace pickerRemovedIds: string[] = [];
  /** 选歌勾选态集合：整体替换引用以驱动 @Trace 通知，选歌行在 build 中读取。 */
  @Trace pickerExistingSet: Set<string> = new Set<string>();
  @Trace pickerSelectedSet: Set<string> = new Set<string>();
  @Trace pickerRemovedSet: Set<string> = new Set<string>();
  @Trace pickerSearch: string = '';
  @Trace pickerActiveLetter: string = '';
  @Trace createName: string = '';
  @Trace renamingPlaylistId: string = '';
  @Trace pendingAddSongs: boolean = false;
  @Trace createParent: SheetKind = SheetKind.NONE;
  @Trace pickerIndexTouching: boolean = false;
  @Trace pickerPendingLetter: string = '';

  private host: PlaylistPickerHost;
  private playlists: PlaylistController;
  private selection: LibrarySelection;

  constructor(host: PlaylistPickerHost, playlists: PlaylistController, selection: LibrarySelection) {
    this.host = host;
    this.playlists = playlists;
    this.selection = selection;
  }

  openPlaylistNameSheet(renamingId: string, addSongs: boolean, initialName: string): void {
    this.host.requestSheetAction(() => {
      this.renamingPlaylistId = renamingId;
      this.pendingAddSongs = addSongs;
      this.createName = initialName;
      this.createParent = this.host.getActiveSheet() === SheetKind.PLAYLIST_PICKER
        ? SheetKind.PLAYLIST_PICKER : SheetKind.NONE;
      this.host.setActiveSheet(SheetKind.CREATE);
      this.host.setKeyboardAvoidMode(KeyboardAvoidMode.NONE);
    });
  }

  openCreateSheet(addSongs: boolean): void {
    this.openPlaylistNameSheet('', addSongs, '');
  }

  canRenamePlaylist(): boolean {
    const playlist: Playlist | undefined = this.host.currentPlaylist();
    return playlist !== undefined && playlist.id !== FAVORITE_PLAYLIST_ID;
  }

  openRenameSheet(): void {
    const playlist: Playlist | undefined = this.host.currentPlaylist();
    if (playlist === undefined || playlist.id === FAVORITE_PLAYLIST_ID) {
      return;
    }
    this.openPlaylistNameSheet(playlist.id, false, I18n.displayPlaylistName(playlist));
  }

  closeCreateSheet(): void {
    this.host.setActiveSheet(SheetKind.NONE);
    this.renamingPlaylistId = '';
    this.createParent = SheetKind.NONE;
    this.pendingAddSongs = false;
    this.createName = '';
    this.host.setKeyboardAvoidMode(KeyboardAvoidMode.OFFSET);
  }

  cancelCreateSheet(): void {
    const parent: SheetKind = this.createParent;
    this.renamingPlaylistId = '';
    this.createParent = SheetKind.NONE;
    this.pendingAddSongs = false;
    this.createName = '';
    this.host.setKeyboardAvoidMode(KeyboardAvoidMode.OFFSET);
    this.host.setActiveSheet(parent);
  }

  confirmCreatePlaylist(): void {
    const newName: string = this.createName.trim();
    if (newName.length === 0) {
      this.host.toast(I18n.t('playlist_name_required'), TOAST_NORMAL_MS);
      return;
    }
    if (this.renamingPlaylistId.length > 0) {
      const targetId: string = this.renamingPlaylistId;
      const current: Playlist | undefined = this.playlists.getPlaylist(targetId);
      if (current !== undefined && current.name === newName) {
        this.closeCreateSheet();
        return;
      }
      if (!this.playlists.renamePlaylist(targetId, newName)) {
        this.host.toast(I18n.t('playlist_name_exists'), TOAST_NORMAL_MS);
        return;
      }
      this.createName = '';
      this.closeCreateSheet();
      this.host.toast(I18n.t('renamed_playlist', newName), TOAST_NORMAL_MS);
      return;
    }
    const playlist: Playlist | undefined = this.playlists.createPlaylist(newName);
    if (playlist === undefined) {
      this.host.toast(I18n.t('playlist_name_exists'), TOAST_NORMAL_MS);
      return;
    }
    if (this.pendingAddSongs && this.pickerSongIds.length > 0) {
      this.playlists.addSongsToPlaylist(playlist.id, this.pickerSongIds);
    }
    this.pendingAddSongs = false;
    this.pickerSongIds = [];
    this.selection.exit();
    this.createName = '';
    this.closeCreateSheet();
    this.host.toast(I18n.t('created_playlist', playlist.name), TOAST_NORMAL_MS);
  }

  addSelectedToPlaylist(playlistId: string): void {
    if (this.pickerSongIds.length === 0) {
      return;
    }
    const added: number = this.playlists.addSongsToPlaylist(playlistId, this.pickerSongIds);
    this.host.setActiveSheet(SheetKind.NONE);
    this.pickerSongIds = [];
    this.selection.exit();
    this.host.toast(added > 0 ? I18n.plural('added_song_count', added)
      : I18n.t('songs_already_in_playlist'), TOAST_NORMAL_MS);
  }

  /** 保存整个当前播放队列到歌单。 */
  openQueueSavePicker(): void {
    const songs: Song[] = this.host.getCurrentQueueSongs();
    if (songs.length === 0) {
      return;
    }
    this.host.requestSheetAction(() => {
      this.pickerSongIds = songs.map((song: Song): string => song.id);
      this.host.setSheetParent(SheetKind.QUEUE);
      this.host.setActiveSheet(SheetKind.PLAYLIST_PICKER);
    });
  }

  isPickerSelected(id: string): boolean {
    return this.pickerSelectedIds.indexOf(id) >= 0;
  }

  /** 歌单内歌曲默认勾选，取消勾选即待移出；歌单外歌曲按本次勾选显示。 */
  isPickerChecked(id: string): boolean {
    if (this.pickerExistingSet.has(id)) {
      return !this.pickerRemovedSet.has(id);
    }
    return this.pickerSelectedSet.has(id);
  }

  private syncPickerSets(): void {
    this.pickerExistingSet = new Set<string>(this.pickerExistingIds);
    this.pickerSelectedSet = new Set<string>(this.pickerSelectedIds);
    this.pickerRemovedSet = new Set<string>(this.pickerRemovedIds);
  }

  isPickerExisting(id: string): boolean {
    return this.pickerExistingIds.indexOf(id) >= 0;
  }

  isPickerRemoved(id: string): boolean {
    return this.pickerRemovedIds.indexOf(id) >= 0;
  }

  toggleExistingSong(id: string): void {
    if (this.isPickerRemoved(id)) {
      this.pickerRemovedIds = this.pickerRemovedIds.filter((value: string) => value !== id);
    } else {
      this.pickerRemovedIds = this.pickerRemovedIds.concat([id]);
    }
    this.pickerRemovedSet = new Set<string>(this.pickerRemovedIds);
  }

  togglePickerSong(id: string): void {
    if (this.isPickerExisting(id)) {
      this.toggleExistingSong(id);
      return;
    }
    if (this.isPickerSelected(id)) {
      this.pickerSelectedIds = this.pickerSelectedIds.filter((value: string) => value !== id);
    } else {
      this.pickerSelectedIds = this.pickerSelectedIds.concat([id]);
    }
    this.pickerSelectedSet = new Set<string>(this.pickerSelectedIds);
  }

  openSongPicker(): void {
    if (this.selection.manageMode) {
      this.host.exitManage();
    }
    this.host.getUIContext().getFocusController().clearFocus();
    const playlist: Playlist | undefined =
      this.playlists.getPlaylist(this.host.getSelectedPlaylistId());
    this.pickerExistingIds = playlist !== undefined ? playlist.songIds.slice() : [];
    this.pickerSelectedIds = [];
    this.pickerRemovedIds = [];
    this.pickerSearch = '';
    this.pickerIndexTouching = false;
    this.pickerPendingLetter = '';
    this.pickerActiveLetter = '';
    this.host.clearSearch();
    this.host.setShowSearchBar(false);
    this.syncPickerSets();
    this.host.requestSheetAction(() => {
      this.host.setSheetParent(SheetKind.NONE);
      this.host.setActiveSheet(SheetKind.EDIT_PLAYLIST);
    });
  }

  closeSongPicker(): void {
    this.host.getUIContext().getFocusController().clearFocus();
    if (this.host.getActiveSheet() === SheetKind.EDIT_PLAYLIST) {
      this.host.setActiveSheet(SheetKind.NONE);
    }
    this.pickerSelectedIds = [];
    this.pickerExistingIds = [];
    this.pickerRemovedIds = [];
    this.pickerSearch = '';
    this.pickerActiveLetter = '';
    this.pickerIndexTouching = false;
    this.pickerPendingLetter = '';
    this.syncPickerSets();
  }

  confirmSongPicker(): void {
    const added: number =
      this.playlists.addSongsToPlaylist(this.host.getSelectedPlaylistId(), this.pickerSelectedIds);
    const removed: number =
      this.playlists.removeSongsFromPlaylist(this.host.getSelectedPlaylistId(), this.pickerRemovedIds);
    this.closeSongPicker();
    if (added === 0 && removed === 0) {
      return;
    }
    const parts: string[] = [];
    if (added > 0) {
      parts.push(I18n.t('applied_added', added));
    }
    if (removed > 0) {
      parts.push(I18n.t('applied_removed', removed));
    }
    this.host.toast(I18n.t('applied_changes', parts.join(I18n.t('list_separator'))), TOAST_NORMAL_MS);
  }

  onPickerIndexTouch(event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      this.pickerIndexTouching = true;
      this.pickerPendingLetter = '';
      return;
    }
    if (event.type !== TouchType.Up && event.type !== TouchType.Cancel) {
      return;
    }
    this.pickerIndexTouching = false;
    const letter: string = this.pickerPendingLetter;
    this.pickerPendingLetter = '';
    if (letter.length > 0 && letter !== this.pickerActiveLetter) {
      this.pickerActiveLetter = letter;
    }
  }
}

