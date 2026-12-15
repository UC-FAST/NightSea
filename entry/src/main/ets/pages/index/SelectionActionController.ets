import { UIContext } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { Song } from '../../model/Song';
import { FAVORITE_PLAYLIST_ID, Playlist } from '../../model/Playlist';
import { I18n } from '../../common/I18n';
import { Theme } from '../../common/Theme';
import { noteFailure } from '../../common/SafeTask';
import { TOAST_DEFAULT_MS, TOAST_ERROR_MS, TOAST_SHORT_MS } from '../../common/Timing';
import {
  CloudAudioActionResult,
  cloudAudioUploadResultKey
} from '../../model/CloudAudioActionResult';

export interface SelectionActionHost {
  getSelectedIds: () => string[];
  containsAll: (ids: string[]) => boolean;
  replaceSelection: (ids: string[]) => void;
  exitSelection: () => void;
  isFavorite: (songId: string) => boolean;
  toggleFavorite: (songId: string) => void;
  isDetailView: () => boolean;
  detailSongs: () => Song[];
  filteredSongs: () => Song[];
  isSelectableSong: (song: Song) => boolean;
  managePlaylists: () => boolean;
  manageConnections: () => boolean;
  nasConnectionIds: () => string[];
  visiblePlaylists: () => Playlist[];
  blockSong: (songId: string) => boolean;
  refreshBlockedSources: () => void;
  ensureGroupDetailValid: () => void;
  uploadSongsToCloud: (ids: string[]) => Promise<CloudAudioActionResult>;
  uploadableSongIds: (ids: string[]) => string[];
  nasUploadableSongIds: (ids: string[]) => string[];
  uploadSongsToNas: (ids: string[]) => void;
  removeSongs: (ids: string[]) => Promise<void>;
  /** 选中歌曲中已同步/正在同步云端的数量，用于删除确认文案。 */
  cloudSyncedSongCount: (ids: string[]) => number;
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
    const selected: string[] = this.host.getSelectedIds();
    let count: number = 0;
    for (let i = 0; i < selected.length; i++) {
      if (!this.host.isFavorite(selected[i])) {
        this.host.toggleFavorite(selected[i]);
        count++;
      }
    }
    this.host.exitSelection();
    this.host.toast(count > 0 ? I18n.plural('favorited_count', count)
      : I18n.t('all_favorited'), TOAST_DEFAULT_MS);
  }

  async uploadCloud(): Promise<void> {
    const selected: string[] = this.host.uploadableSongIds(this.host.getSelectedIds().slice());
    this.host.exitSelection();
    if (selected.length === 0) {
      this.host.toast(I18n.t('cloud_audio_upload_no_local'), TOAST_ERROR_MS);
      return;
    }
    try {
      const result: CloudAudioActionResult = await this.host.uploadSongsToCloud(selected);
      this.host.toast(I18n.t(cloudAudioUploadResultKey(result)),
        result === CloudAudioActionResult.SUCCESS ? TOAST_DEFAULT_MS : TOAST_ERROR_MS);
    } catch (error) {
      const err = error as BusinessError;
      noteFailure('SelectionAction', 'uploadCloud', err);
      this.host.toast(I18n.t('cloud_audio_upload_failed'), TOAST_ERROR_MS);
    }
  }

  uploadNas(): void {
    const selected: string[] = this.host.nasUploadableSongIds(this.host.getSelectedIds().slice());
    this.host.exitSelection();
    if (selected.length === 0) {
      this.host.toast(I18n.t('nas_upload_no_local'), TOAST_ERROR_MS);
      return;
    }
    this.host.uploadSongsToNas(selected);
  }

  confirmBlock(): void {
    const selected: string[] = this.host.getSelectedIds();
    if (selected.length === 0) {
      return;
    }
    const count: number = selected.length;
    this.host.getUIContext().showAlertDialog({
      title: I18n.t('block_song_title'),
      message: I18n.plural('block_selected_message', count),
      autoCancel: true,
      primaryButton: {
        value: I18n.t('cancel'),
        action: () => {
        }
      },
      secondaryButton: {
        value: I18n.t('block'),
        fontColor: Theme.DANGER,
        action: () => {
          this.blockSelected();
        }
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
    const message: string = count === 1
      ? I18n.t(cloudWarning ? 'delete_song_message_one_cloud' : 'delete_song_message_one_local')
      : I18n.plural(cloudWarning ? 'delete_song_message_many_cloud'
        : 'delete_song_message_many_local', count);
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
    this.host.getUIContext().showAlertDialog({
      title: I18n.t('delete_playlists_title'),
      message: count === 1
        ? I18n.t('delete_playlist_message_one')
        : I18n.plural('delete_playlists_message_many', count),
      autoCancel: true,
      primaryButton: {
        value: I18n.t('cancel'),
        action: () => {
        }
      },
      secondaryButton: {
        value: I18n.t('delete'),
        fontColor: Theme.DANGER,
        action: () => {
          for (let i = 0; i < targets.length; i++) {
            this.host.deletePlaylist(targets[i]);
            if (this.host.getSelectedPlaylistId() === targets[i]) {
              this.host.setSelectedPlaylistId('');
            }
          }
          this.host.exitSelection();
        }
      }
    });
  }

  confirmDeleteConnections(ids: string[]): void {
    if (ids.length === 0) {
      return;
    }
    this.host.getUIContext().showAlertDialog({
      title: I18n.t('webdav_delete_title'),
      message: I18n.t('webdav_delete_message'),
      autoCancel: true,
      primaryButton: {
        value: I18n.t('webdav_cancel'),
        action: () => {
        }
      },
      secondaryButton: {
        value: I18n.t('webdav_delete'),
        fontColor: Theme.DANGER,
        action: () => {
          this.host.exitSelection();
          this.host.deleteConnections(ids.slice()).catch((err: BusinessError) => {
            noteFailure('SelectionAction', 'deleteConnections', err);
          });
        }
      }
    });
  }

  private blockSelected(): void {
    const ids: string[] = this.host.getSelectedIds().slice();
    let count: number = 0;
    for (let i = 0; i < ids.length; i++) {
      if (this.host.blockSong(ids[i])) {
        count++;
      }
    }
    this.host.exitSelection();
    this.host.refreshBlockedSources();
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
