import { Song } from '../../model/Song';
import { I18n } from '../../common/I18n';
import { TOAST_SHORT_MS } from '../../common/Timing';
import { SheetKind } from '../../common/library/LibraryTypes';

export interface SongActionHost {
  getSong: () => Song | undefined;
  setSong: (song: Song) => void;
  setActiveSheet: (sheet: SheetKind) => void;
  setSheetParent: (sheet: SheetKind) => void;
  setLyricsMenu: (open: boolean) => void;
  getLyricsSourceLoading: () => string;
  setLyricsSourceLoading: (source: string) => void;
  openPlaylistPicker: (song: Song) => void;
  setInfoSong: (song: Song) => void;
  downloadSong: (songId: string) => Promise<boolean>;
  playNext: (songId: string) => void;
  isInQueue: (songId: string) => boolean;
  addToQueueEnd: (songId: string) => boolean;
  shareSong: (song: Song) => void;
  saveSongAs: (song: Song) => void;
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
    setInfoSong: (song: Song): void => {
    },
    downloadSong: (songId: string): Promise<boolean> => Promise.resolve(false),
    playNext: (songId: string): void => {
    },
    isInQueue: (songId: string): boolean => false,
    addToQueueEnd: (songId: string): boolean => false,
    shareSong: (song: Song): void => {
    },
    saveSongAs: (song: Song): void => {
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
    this.host.setSong(song);
    this.host.setLyricsMenu(false);
    this.host.setLyricsSourceLoading('');
    this.host.setSheetParent(SheetKind.NONE);
    this.host.setActiveSheet(SheetKind.SONG_ACTIONS);
  }

  openLyricsMenu(song: Song): void {
    this.host.setSong(song);
    this.host.setLyricsSourceLoading('');
    this.host.setSheetParent(SheetKind.NONE);
    this.host.setLyricsMenu(true);
    this.host.setActiveSheet(SheetKind.SONG_ACTIONS);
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
    await this.host.searchLyricsFromSource(song.id, source);
    const current: Song | undefined = this.host.getSong();
    if (this.host.getLyricsSourceLoading() !== source || current === undefined ||
      current.id !== song.id) {
      return;
    }
    this.host.setLyricsSourceLoading('');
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
