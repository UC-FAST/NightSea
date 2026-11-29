import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { TOAST_DEFAULT_MS, TOAST_SHORT_MS } from '../../../common/Timing';
import { Song, SongSortMode } from '../../../model/Song';
import { resolveWindowHeightVp } from '../../../common/WindowMetrics';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { SongInfoSheet } from '../../../components/SongInfoSheet';
import { SortSheet } from './SortSheet';
import { PlaylistSortSheet } from './PlaylistSortSheet';
import { QueueSheet } from './QueueSheet';
import { ImportSheet } from './ImportSheet';
import { CreatePlaylistSheet } from './CreatePlaylistSheet';
import { PlaylistPickerSheet } from './PlaylistPickerSheet';
import { SongActionSheet } from './SongActionSheet';
import { SheetKind } from '../../../common/library/LibraryTypes';
import { PlaylistPickerController } from '../../../viewmodel/controllers/PlaylistPickerController';
import { SongActionController } from '../SongActionController';
import { QUEUE_LIST_MIN_HEIGHT, QUEUE_SHEET_BOTTOM_RESERVE } from '../../../common/library/LibraryConstants';

@Component
export struct SheetHostView {
  @ObjectLink vm: PlayerViewModel;
  @ObjectLink picker: PlaylistPickerController;
  songActions: SongActionController = new SongActionController();
  @Link activeSheet: SheetKind;
  @Link lyricsMenu: boolean;
  @Prop lyricsMenuStandalone: boolean = false;
  @Link lyricsSourceLoading: string;
  @Link sheetParent: SheetKind;
  @Prop keyboardHeight: number = 0;
  /** 当前窗口高度（vp）：队列面板按窗口而非整块屏幕限高。 */
  @Prop windowHeightVp: number = 0;
  @Prop languageVersion: number = 0;
  @Prop compactWide: boolean = false;
  @Prop compactScreen: boolean = false;
  @Prop safeTop: number = 0;
  @Prop currentSongId: string = '';
  @Prop sortMode: number = 0;
  @Prop sortAscending: boolean = true;
  @Prop playlistSortMode: number = 0;
  @Prop playlistSortAscending: boolean = true;
  @Prop actionSongId: string = '';
  @Prop actionSongTitle: string = '';
  @Prop actionSongArtist: string = '';
  @Prop actionSongCloudOnly: boolean = false;
  @Prop infoSongId: string = '';
  @Prop infoSongTitle: string = '';
  @Prop infoSongArtist: string = '';
  @Prop infoSongAlbum: string = '';
  @Prop infoSongContentHash: string = '';
  @Prop infoSongFilePath: string = '';
  @Prop infoSongSourcePath: string = '';
  @Prop infoSongCoverPath: string = '';
  /** 封面版本：云端/联网封面落盘后驱动信息/队列面板封面重建。 */
  @StorageProp('coverVersion') private coverVersionMirror: number = 0;
  @Prop infoSongDurationMs: number = 0;
  @Prop infoSongSize: number = 0;
  @Prop infoSongCloudOnly: boolean = false;
  @Prop infoSongLoudnessGainDb: number = 0;
  @Prop infoSongLoudnessReady: boolean = false;
  @Prop infoSongLoudnessSource: string = '';
  onToggleSortDirection: () => void = () => {
  };
  onSortSelect: (mode: SongSortMode, ascending: boolean) => void = () => {
  };
  onPlaylistSortToggle: () => void = () => {
  };
  onPlaylistSortSelect: (mode: number, ascending: boolean) => void = () => {
  };
  onSyncFolder: () => void = () => {
  };
  onToast: (message: string, duration: number) => void = () => {
  };

  private queueListHeight(): number {
    const maxHeight: number =
      resolveWindowHeightVp(this.windowHeightVp, this.getUIContext()) -
        this.safeTop - QUEUE_SHEET_BOTTOM_RESERVE;
    return Math.max(QUEUE_LIST_MIN_HEIGHT, maxHeight);
  }
  @Builder
  SongActionsBody() {
    SongActionSheet({
      songId: this.actionSongId,
      title: this.actionSongTitle,
      artist: this.actionSongArtist,
      lyricsMenu: this.lyricsMenu,
      lyricsMenuStandalone: this.lyricsMenuStandalone,
      lyricsSourceLoading: this.lyricsSourceLoading,
      lyricsSourceVersion: this.vm.lyricsSourceVersion,
      cloudOnly: this.actionSongCloudOnly,
      onClose: () => {
        this.activeSheet = SheetKind.NONE;
      },
      onBackLyrics: () => {
        this.lyricsMenu = false;
      },
      onNext: () => {
        this.songActions.next();
      },
      onAddToQueue: () => {
        this.songActions.addToQueue();
      },
      onAddToPlaylist: () => {
        this.songActions.addToPlaylist();
      },
      onShare: () => {
        this.songActions.share();
      },
      onSaveAs: () => {
        this.songActions.saveAs();
      },
      onOpenLyricsMenu: () => {
        this.lyricsMenu = true;
      },
      onOpenInfo: () => {
        this.songActions.info();
      },
      onBlock: () => {
        this.songActions.block();
      },
      onDelete: () => {
        this.songActions.delete();
      },
      onPickLocalLyrics: () => {
        this.songActions.pickLocalLyrics();
      },
      onPickLyricsSource: (source: string) => {
        this.songActions.searchLyricsSource(source);
      },
      onClearLyrics: () => {
        this.songActions.clearLyrics();
      }
    })
  }

  @Builder
  SongInfoBody() {
    SongInfoSheet({
      songId: this.infoSongId,
      title: this.infoSongTitle,
      artist: this.infoSongArtist,
      album: this.infoSongAlbum,
      contentHash: this.infoSongContentHash,
      filePath: this.infoSongFilePath,
      sourcePath: this.infoSongSourcePath,
      coverPath: this.infoSongCoverPath,
      initialDurationMs: this.infoSongDurationMs,
      initialFileSize: this.infoSongSize,
      playCount: this.vm.playCount(this.infoSongId),
      cloudOnly: this.infoSongCloudOnly,
      sourceVersion: this.vm.lyricsSourceVersion,
      coverVersion: this.coverVersionMirror,
      libraryVersion: this.vm.libraryVersion,
      loudnessGainDb: this.infoSongLoudnessGainDb,
      loudnessReady: this.infoSongLoudnessReady,
      loudnessSource: this.infoSongLoudnessSource,
      volumeBalance: this.vm.volumeBalance,
      loudnessVersion: this.vm.loudnessVersion,
      showBack: this.sheetParent === SheetKind.SONG_ACTIONS,
      onBack: () => {
        this.sheetParent = SheetKind.NONE;
        this.lyricsMenu = false;
        this.activeSheet = SheetKind.SONG_ACTIONS;
      },
      onRefreshCover: () => this.vm.covers.refreshCover(this.infoSongId),
      onClose: () => {
        this.activeSheet = SheetKind.NONE;
      }
    })
  }

  build() {
    if (this.activeSheet === SheetKind.SORT) {
      SortSheet({
        sortMode: this.sortMode,
        ascending: this.sortAscending,
        onClose: () => {
          this.activeSheet = SheetKind.NONE;
        },
        onToggleDirection: () => {
          this.onToggleSortDirection();
        },
        onSelect: (mode: SongSortMode, ascending: boolean) => {
          this.onSortSelect(mode, ascending);
          this.activeSheet = SheetKind.NONE;
        }
      })
    } else if (this.activeSheet === SheetKind.PLAYLIST_SORT) {
      PlaylistSortSheet({
        sortMode: this.playlistSortMode,
        ascending: this.playlistSortAscending,
        onClose: () => {
          this.activeSheet = SheetKind.NONE;
        },
        onToggleDirection: () => {
          this.onPlaylistSortToggle();
        },
        onSelect: (mode: number, ascending: boolean) => {
          this.onPlaylistSortSelect(mode, ascending);
        }
      })
    } else if (this.activeSheet === SheetKind.QUEUE) {
      QueueSheet({
        vm: this.vm,
        queueVersion: this.vm.queueVersion,
        libraryVersion: this.vm.libraryVersion,
        blockedVersion: this.vm.blockedVersion,
        currentSongId: this.currentSongId,
        coverVersion: this.coverVersionMirror,
        listHeight: this.queueListHeight(),
        languageVersion: this.languageVersion,
        onClose: () => {
          this.activeSheet = SheetKind.NONE;
        },
        onClear: () => {
          this.vm.clearPlayQueueByUser();
          this.onToast(I18n.t('cleared_queue'), TOAST_SHORT_MS);
        },
        onSaveToPlaylist: () => {
          this.picker.openQueueSavePicker();
        },
        onPlay: (songId: string) => {
          this.vm.playSongById(songId);
        },
        onRemove: (song: Song) => {
          this.vm.removeFromQueue(song.id);
        }
      })
    } else if (this.activeSheet === SheetKind.IMPORT) {
      ImportSheet({
        folderSupported: this.vm.musicFolders.canPickMusicFolder(),
        onClose: () => {
          this.activeSheet = SheetKind.NONE;
        },
        onImportFiles: () => {
          if (this.vm.isImporting || this.vm.folderSyncing) {
            this.onToast(I18n.t('import_in_progress'), TOAST_DEFAULT_MS);
            return;
          }
          this.activeSheet = SheetKind.NONE;
          this.vm.importer.importSongs();
        },
        onImportFolder: () => {
          if (this.vm.isImporting || this.vm.folderSyncing) {
            this.onToast(I18n.t('import_in_progress'), TOAST_DEFAULT_MS);
            return;
          }
          if (!this.vm.musicFolders.canPickMusicFolder()) {
            this.onToast(I18n.t('folder_unsupported'), TOAST_DEFAULT_MS);
            return;
          }
          this.activeSheet = SheetKind.NONE;
          this.vm.musicFolders.addMusicFolder();
        },
        onSyncFolder: () => {
          this.onSyncFolder();
        }
      })
    } else if (this.activeSheet === SheetKind.CREATE) {
      CreatePlaylistSheet({
        picker: this.picker,
        renaming: this.picker.renamingPlaylistId.length > 0,
        subtitle: this.picker.pendingAddSongs
          ? I18n.plural('new_playlist_selection', this.picker.pickerSongIds.length) : '',
        keyboardHeight: this.keyboardHeight,
        onCancel: () => {
          this.picker.cancelCreateSheet();
        },
        onConfirm: () => {
          this.picker.confirmCreatePlaylist();
        }
      })
    } else if (this.activeSheet === SheetKind.PLAYLIST_PICKER) {
      PlaylistPickerSheet({
        vm: this.vm,
        selectedCount: this.picker.pickerSongIds.length,
        showBack: this.sheetParent === SheetKind.SONG_ACTIONS || this.sheetParent === SheetKind.QUEUE,
        languageVersion: this.languageVersion,
        onBack: () => {
          const parent: SheetKind = this.sheetParent;
          this.sheetParent = SheetKind.NONE;
          this.picker.pickerSongIds = [];
          this.lyricsMenu = false;
          this.activeSheet = parent === SheetKind.QUEUE ? SheetKind.QUEUE : SheetKind.SONG_ACTIONS;
        },
        onClose: () => {
          this.picker.pickerSongIds = [];
          this.activeSheet = SheetKind.NONE;
        },
        onNewPlaylist: () => {
          this.picker.openCreateSheet(true);
        },
        onPick: (playlistId: string) => {
          this.picker.addSelectedToPlaylist(playlistId);
        }
      })
    } else if (this.activeSheet === SheetKind.SONG_ACTIONS) {
      if (this.compactWide || this.compactScreen) {
        Scroll() {
          this.SongActionsBody()
        }
        .width('100%')
        .height('100%')
        .scrollBar(BarState.Off)
      } else {
        this.SongActionsBody()
      }
    } else if (this.activeSheet === SheetKind.SONG_INFO) {
      if (this.compactWide || this.compactScreen) {
        Scroll() {
          this.SongInfoBody()
        }
        .width('100%')
        .height('100%')
        .scrollBar(BarState.Off)
      } else {
        this.SongInfoBody()
      }
    } else {
      Column()
        .width('100%')
        .height(1)
    }
  }
}
