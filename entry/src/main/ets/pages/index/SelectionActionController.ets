import { UIContext } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { Song } from '../../model/Song';
import { FAVORITE_PLAYLIST_ID, Playlist } from '../../model/Playlist';
import { I18n } from '../../common/I18n';
import { Theme } from '../../common/Theme';
import { showConfirmDialog } from '../../common/Dialog';
import { deleteSongMessageKey } from '../../common/DeleteSongDialogText';
import { noteFailure } from '../../common/BackgroundFailure';
import { TOAST_DEFAULT_MS, TOAST_SHORT_MS } from '../../common/UiTiming';

export interface SelectionActionHost {
  getSelectedIds: () => string[];
  containsAll: (ids: string[]) => boolean;
  replaceSelection: (ids: string[]) => void;
  exitSelection: () => void;
  likeSongs: (ids: string[]) => number;
  isDetailView: () => boolean;
  detailSongs: () => Song[];
  filteredSongs: () => Song[];
  isSelectableSong: (song: Song) => boolean;
  managePlaylists: () => boolean;
  manageConnections: () => boolean;
  nasConnectionIds: () => string[];
  visiblePlaylists: () => Playlist[];
  blockSongs: (ids: string[]) => number;
  refreshSourcesAndVisibleItems: () => void;
  ensureGroupDetailValid: () => void;
  removeSongs: (ids: string[]) => Promise<void>;
  /** 选中歌曲中已同步/正在同步云端的数量，用于删除确认文案。 */
  cloudSyncedSongCount: (ids: string[]) => number;
  /** 选中歌曲中带应用内自有音频副本的数量，用于删除确认文案。 */
  ownedAudioCopyCount: (ids: string[]) => number;
  /** 云同步开启时才允许删除云端记录，也才提示云端删除。 */
  canDeleteCloudRecords: () => boolean;
  deleteConnections: (ids: string[]) => Promise<void>;
  deletePlaylist: (playlistId: string) => void;
  getSelectedPlaylistId: () => string;
  setSelectedPlaylistId: (playlistId: string) => void;
  toast: (message: string, duration: number) => void;
  getUIContext: () => UIContext;
}

export class SelectionActionController {
  private host: SelectionActionHost;

  constructor(host: SelectionActionHost) {
    this.host = host;
  }

  like(): void {
    const ids: string[] = this.host.getSelectedIds().slice();
    const count: number = this.host.likeSongs(ids);
    this.host.exitSelection();
    this.host.toast(count > 0 ? I18n.plural('favorited_count', count)
      : I18n.t('all_favorited'), TOAST_DEFAULT_MS);
  }

  confirmBlock(): void {
    const selected: string[] = this.host.getSelectedIds();
    if (selected.length === 0) {
      return;
    }
    const count: number = selected.length;
    showConfirmDialog(this.host.getUIContext(), {
      title: I18n.t('block_song_title'),
      message: I18n.plural('block_selected_message', count),
      confirmLabel: I18n.t('block'),
      cancelLabel: I18n.t('cancel'),
      onConfirm: () => {
        this.blockSelected();
      }
    });
  }

  allSelected(): boolean {
    return this.host.containsAll(this.selectableIds());
  }

  toggleSelectAll(): void {
    if (this.allSelected()) {
      this.host.replaceSelection([]);
      return;
    }
    this.host.replaceSelection(this.selectableIds());
  }

  async confirmDelete(ids: string[]): Promise<void> {
    if (ids.length === 0) {
      return;
    }
    const count: number = ids.length;
    const cloudWarning: boolean = this.host.canDeleteCloudRecords() &&
      this.host.cloudSyncedSongCount(ids) > 0;
    const hasOwnedCopy: boolean = this.host.ownedAudioCopyCount(ids) > 0;
    const message: string = count === 1
      ? I18n.t(deleteSongMessageKey(true, hasOwnedCopy, cloudWarning))
      : I18n.plural(deleteSongMessageKey(false, hasOwnedCopy, cloudWarning), count);
    try {
      const result = await this.host.getUIContext().getPromptAction().showDialog({
        title: I18n.t('delete_song_title'),
        message: message,
        buttons: [
          { text: I18n.t('cancel'), color: Theme.TEXT_2 },
          { text: I18n.t('delete'), color: Theme.DANGER }
        ]
      });
      if (result.index === 1) {
        this.performDelete(ids);
      }
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      noteFailure('SelectionAction', 'show delete dialog', error);
    }
  }

  confirmDeletePlaylists(ids: string[]): void {
    const targets: string[] = ids.filter((id: string) => id !== FAVORITE_PLAYLIST_ID);
    if (targets.length === 0) {
      this.host.toast(I18n.t('favorites_cannot_delete'), TOAST_SHORT_MS);
      return;
    }
    const count: number = targets.length;
    showConfirmDialog(this.host.getUIContext(), {
      title: I18n.t('delete_playlists_title'),
      message: count === 1
        ? I18n.t('delete_playlist_message_one')
        : I18n.plural('delete_playlists_message_many', count),
      confirmLabel: I18n.t('delete'),
      cancelLabel: I18n.t('cancel'),
      onConfirm: () => {
        for (let i = 0; i < targets.length; i++) {
          this.host.deletePlaylist(targets[i]);
          if (this.host.getSelectedPlaylistId() === targets[i]) {
            this.host.setSelectedPlaylistId('');
          }
        }
        this.host.exitSelection();
      }
    });
  }

  confirmDeleteConnections(ids: string[]): void {
    if (ids.length === 0) {
      return;
    }
    showConfirmDialog(this.host.getUIContext(), {
      title: I18n.t('webdav_delete_title'),
      message: I18n.t('webdav_delete_message'),
      confirmLabel: I18n.t('webdav_delete'),
      cancelLabel: I18n.t('webdav_cancel'),
      onConfirm: () => {
        this.host.exitSelection();
        this.host.deleteConnections(ids.slice()).catch((err: BusinessError) => {
          noteFailure('SelectionAction', 'deleteConnections', err);
        });
      }
    });
  }

  private blockSelected(): void {
    const count: number = this.host.blockSongs(this.host.getSelectedIds().slice());
    this.host.exitSelection();
    this.host.refreshSourcesAndVisibleItems();
    this.host.ensureGroupDetailValid();
    this.host.toast(count > 0 ? I18n.plural('blocked_count', count)
      : I18n.t('all_blocked'), TOAST_DEFAULT_MS);
  }

  private selectableSongs(): Song[] {
    if (this.host.isDetailView()) {
      return this.host.detailSongs();
    }
    return this.host.filteredSongs();
  }

  private selectableIds(): string[] {
    const ids: string[] = [];
    if (this.host.manageConnections()) {
      return this.host.nasConnectionIds();
    }
    if (this.host.managePlaylists()) {
      const lists: Playlist[] = this.host.visiblePlaylists();
      for (let i = 0; i < lists.length; i++) {
        if (lists[i].id !== FAVORITE_PLAYLIST_ID) {
          ids.push(lists[i].id);
        }
      }
      return ids;
    }
    const songs: Song[] = this.selectableSongs();
    for (let i = 0; i < songs.length; i++) {
      if (this.host.isSelectableSong(songs[i])) {
        ids.push(songs[i].id);
      }
    }
    return ids;
  }

  private performDelete(ids: string[]): void {
    this.host.exitSelection();
    this.host.removeSongs(ids).then(() => {
      this.host.ensureGroupDetailValid();
    }).catch((err: BusinessError) => {
      noteFailure('SelectionAction', 'removeSongs', err);
    });
  }
}
