import { BusinessError } from '@kit.BasicServicesKit';
import { Song } from '../../model/Song';
import { I18n } from '../../common/I18n';
import { noteFailure } from '../../common/SafeTask';
import {
  TOAST_DEFAULT_MS,
  TOAST_ERROR_MS,
  TOAST_NORMAL_MS,
  TOAST_SHORT_MS
} from '../../common/Timing';
import { SheetKind } from '../../common/library/LibraryTypes';
import {
  CloudAudioActionResult,
  cloudAudioUploadResultKey
} from '../../model/CloudAudioActionResult';
import { isNasUploadableSong } from '../../service/webdav/WebDavUploadRules';

interface SongActionHost {
  getSong: () => Song | undefined;
  setSong: (song: Song) => void;
  requestSheetAction: (action: () => void) => void;
  setActiveSheet: (sheet: SheetKind) => void;
  setSheetParent: (sheet: SheetKind) => void;
  setLyricsMenu: (open: boolean) => void;
  getLyricsSourceLoading: () => string;
  setLyricsSourceLoading: (source: string) => void;
  openPlaylistPicker: (song: Song) => void;
  getSelectedPlaylistId: () => string;
  isPlaylistDetail: () => boolean;
  getActionPlaylistId: () => string;
  setActionPlaylistId: (playlistId: string) => void;
  removeSongsFromPlaylist: (playlistId: string, songIds: string[]) => number;
  setInfoSong: (song: Song) => void;
  downloadSong: (songId: string) => Promise<boolean>;
  downloadOnlineSong: (song: Song) => void;
  playNext: (songId: string) => void;
  isInQueue: (songId: string) => boolean;
  addToQueueEnd: (songId: string) => boolean;
  shareSong: (song: Song) => void;
  saveSongAs: (song: Song) => void;
  uploadSongsToCloud: (songIds: string[]) => Promise<CloudAudioActionResult>;
  openNasUpload: (songIds: string[], connectionId: string) => void;
  pickLocalLyrics: (songId: string) => void;
  searchLyricsFromSource: (songId: string, source: string) => Promise<boolean>;
  setLyricsOffset: (songId: string, offsetMs: number) => boolean;
  clearLyrics: (songId: string) => void;
  deleteSong: (songId: string) => void;
  toast: (message: string, duration: number) => void;
  showBlockDialog: (song: Song) => void;
}

export class SongActionController {
  private host: SongActionHost = {
    getSong: (): Song | undefined => undefined,
    setSong: (song: Song): void => {
    },
    requestSheetAction: (action: () => void): void => {
      action();
    },
    setActiveSheet: (sheet: SheetKind): void => {
    },
    setSheetParent: (sheet: SheetKind): void => {
    },
    setLyricsMenu: (open: boolean): void => {
    },
    getLyricsSourceLoading: (): string => '',
    setLyricsSourceLoading: (source: string): void => {
    },
    openPlaylistPicker: (song: Song): void => {
    },
    getSelectedPlaylistId: (): string => '',
    isPlaylistDetail: (): boolean => false,
    getActionPlaylistId: (): string => '',
    setActionPlaylistId: (playlistId: string): void => {
    },
    removeSongsFromPlaylist: (playlistId: string, songIds: string[]): number => 0,
    setInfoSong: (song: Song): void => {
    },
    downloadSong: (songId: string): Promise<boolean> => Promise.resolve(false),
    downloadOnlineSong: (song: Song): void => {
    },
    playNext: (songId: string): void => {
    },
    isInQueue: (songId: string): boolean => false,
    addToQueueEnd: (songId: string): boolean => false,
    shareSong: (song: Song): void => {
    },
    saveSongAs: (song: Song): void => {
    },
    uploadSongsToCloud: (songIds: string[]): Promise<CloudAudioActionResult> =>
      Promise.resolve(CloudAudioActionResult.FAILED),
    openNasUpload: (songIds: string[], connectionId: string): void => {
    },
    pickLocalLyrics: (songId: string): void => {
    },
    searchLyricsFromSource: (songId: string, source: string): Promise<boolean> => Promise.resolve(false),
    setLyricsOffset: (songId: string, offsetMs: number): boolean => false,
    clearLyrics: (songId: string): void => {
    },
    deleteSong: (songId: string): void => {
    },
    toast: (message: string, duration: number): void => {
    },
    showBlockDialog: (song: Song): void => {
    }
  };

  bind(host: SongActionHost): void {
    this.host = host;
  }

  open(song: Song): void {
    this.host.requestSheetAction(() => {
      this.host.setSong(song);
      this.host.setLyricsMenu(false);
      this.host.setLyricsSourceLoading('');
      this.host.setSheetParent(SheetKind.NONE);
      this.host.setActionPlaylistId(
        this.host.isPlaylistDetail() ? this.host.getSelectedPlaylistId() : '');
      this.host.setActiveSheet(SheetKind.SONG_ACTIONS);
    });
  }

  openLyricsMenu(song: Song): void {
    this.host.requestSheetAction(() => {
      this.host.setSong(song);
      this.host.setLyricsSourceLoading('');
      this.host.setSheetParent(SheetKind.NONE);
      this.host.setActionPlaylistId('');
      this.host.setLyricsMenu(true);
      this.host.setActiveSheet(SheetKind.SONG_ACTIONS);
    });
  }

  async next(): Promise<void> {
    const song: Song | undefined = this.host.getSong();
    if (song === undefined) {
      return;
    }
    this.host.setActiveSheet(SheetKind.NONE);
    if (song.cloudOnly && !(await this.host.downloadSong(song.id))) {
      return;
    }
    this.host.playNext(song.id);
    this.host.toast(I18n.t('set_play_next'), TOAST_SHORT_MS);
  }

  async addToQueue(): Promise<void> {
    const song: Song | undefined = this.host.getSong();
    if (song === undefined) {
      return;
    }
    this.host.setActiveSheet(SheetKind.NONE);
    if (song.cloudOnly && !(await this.host.downloadSong(song.id))) {
      return;
    }
    const already: boolean = this.host.isInQueue(song.id);
    const added: boolean = this.host.addToQueueEnd(song.id);
    if (!added) {
      this.host.toast(I18n.t('added_to_queue'), TOAST_SHORT_MS);
      return;
    }
    this.host.toast(already ? I18n.t('queue_song_already_present') : I18n.t('added_to_queue'),
      TOAST_SHORT_MS);
  }

  addToPlaylist(): void {
    const song: Song | undefined = this.host.getSong();
    if (song === undefined) {
      return;
    }
    this.host.setLyricsMenu(false);
    this.host.setSheetParent(SheetKind.SONG_ACTIONS);
    this.host.setActiveSheet(SheetKind.PLAYLIST_PICKER);
    this.host.openPlaylistPicker(song);
  }

  /** 歌单二级页：把当前歌曲从当前歌单移出，不删除本地文件。 */
  removeFromPlaylist(): void {
    const song: Song | undefined = this.host.getSong();
    const playlistId: string = this.host.getActionPlaylistId();
    if (song === undefined || playlistId.length === 0) {
      return;
    }
    this.host.setActiveSheet(SheetKind.NONE);
    const removed: number = this.host.removeSongsFromPlaylist(playlistId, [song.id]);
    if (removed > 0) {
      this.host.toast(I18n.t('applied_changes', I18n.t('applied_removed', removed)),
        TOAST_NORMAL_MS);
    }
  }

  share(): void {
    const song: Song | undefined = this.host.getSong();
    if (song === undefined) {
      return;
    }
    this.host.setActiveSheet(SheetKind.NONE);
    this.host.shareSong(song);
  }

  saveAs(): void {
    const song: Song | undefined = this.host.getSong();
    if (song === undefined) {
      return;
    }
    this.host.setActiveSheet(SheetKind.NONE);
    this.host.saveSongAs(song);
  }

  uploadNas(): void {
    this.uploadNasToConnection('');
  }

  uploadNasToConnection(connectionId: string): void {
    const song: Song | undefined = this.host.getSong();
    if (song === undefined || !isNasUploadableSong(song)) {
      return;
    }
    this.host.setActiveSheet(SheetKind.NONE);
    this.host.openNasUpload([song.id], connectionId);
  }

  async uploadCloud(): Promise<void> {
    const song: Song | undefined = this.host.getSong();
    if (song === undefined) {
      return;
    }
    this.host.setActiveSheet(SheetKind.NONE);
    try {
      const result: CloudAudioActionResult = await this.host.uploadSongsToCloud([song.id]);
      const messageKey: string = cloudAudioUploadResultKey(result);
      this.host.toast(I18n.t(messageKey),
        result === CloudAudioActionResult.SUCCESS ? TOAST_DEFAULT_MS : TOAST_ERROR_MS);
    } catch (error) {
      const err = error as BusinessError;
      noteFailure('SongAction', 'uploadCloud', err);
      this.host.toast(I18n.t('cloud_audio_upload_failed'), TOAST_ERROR_MS);
    }
  }

  async downloadCloud(): Promise<void> {
    const song: Song | undefined = this.host.getSong();
    if (song === undefined || !song.cloudOnly) {
      return;
    }
    this.host.setActiveSheet(SheetKind.NONE);
    try {
      const downloaded: boolean = await this.host.downloadSong(song.id);
      if (downloaded) {
        this.host.toast(I18n.t('cloud_audio_download_done'), TOAST_DEFAULT_MS);
      }
    } catch (error) {
      const err = error as BusinessError;
      noteFailure('SongAction', 'downloadCloud', err);
      this.host.toast(I18n.t('cloud_audio_download_failed'), TOAST_ERROR_MS);
    }
  }

  info(): void {
    const song: Song | undefined = this.host.getSong();
    if (song === undefined) {
      return;
    }
    this.host.setInfoSong(song);
    this.host.setLyricsMenu(false);
    this.host.setSheetParent(SheetKind.SONG_ACTIONS);
    this.host.setActiveSheet(SheetKind.SONG_INFO);
  }

  /** NAS 在线歌曲：关闭更多菜单后下载并导入到本地曲库。 */
  downloadOnlineImport(): void {
    const song: Song | undefined = this.host.getSong();
    if (song === undefined || !song.onlineOnly) {
      return;
    }
    this.host.setActiveSheet(SheetKind.NONE);
    this.host.downloadOnlineSong(song);
  }

  pickLocalLyrics(): void {
    const song: Song | undefined = this.host.getSong();
    if (song === undefined) {
      return;
    }
    this.host.setLyricsMenu(false);
    this.host.setActiveSheet(SheetKind.NONE);
    this.host.pickLocalLyrics(song.id);
  }

  async searchLyricsSource(source: string): Promise<void> {
    const song: Song | undefined = this.host.getSong();
    if (song === undefined || this.host.getLyricsSourceLoading().length > 0) {
      return;
    }
    this.host.setLyricsSourceLoading(source);
    try {
      await this.host.searchLyricsFromSource(song.id, source);
    } finally {
      const current: Song | undefined = this.host.getSong();
      if (this.host.getLyricsSourceLoading() === source && (current === undefined ||
        current.id === song.id)) {
        this.host.setLyricsSourceLoading('');
      }
    }
  }

  /** 调整当前操作歌曲的歌词文件偏移；不关闭菜单，便于连续微调。 */
  setLyricsOffset(offsetMs: number): boolean {
    const song: Song | undefined = this.host.getSong();
    if (song === undefined) {
      return false;
    }
    return this.host.setLyricsOffset(song.id, offsetMs);
  }

  clearLyrics(): void {
    const song: Song | undefined = this.host.getSong();
    if (song === undefined) {
      return;
    }
    this.host.setLyricsMenu(false);
    this.host.setActiveSheet(SheetKind.NONE);
    this.host.clearLyrics(song.id);
  }

  block(): void {
    const song: Song | undefined = this.host.getSong();
    if (song === undefined) {
      return;
    }
    this.host.setActiveSheet(SheetKind.NONE);
    this.host.showBlockDialog(song);
  }

  delete(): void {
    const song: Song | undefined = this.host.getSong();
    if (song === undefined) {
      return;
    }
    this.host.setActiveSheet(SheetKind.NONE);
    this.host.deleteSong(song.id);
  }
}
