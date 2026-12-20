import { I18n } from '../../../common/I18n';
import { Debouncer } from '../../../common/Debouncer';
import { Theme } from '../../../common/Theme';
import { isLocalOnlyUploadable } from '../../../common/CloudUploadEligibility';
import { isNasUploadableSong } from '../../../service/nas/NasUploadRules';
import { TOAST_DEFAULT_MS, TOAST_SHORT_MS } from '../../../common/UiTiming';
import { Song, SongSortMode } from '../../../model/Song';
import { PROTOCOL_DLNA } from '../../../model/NasConnection';
import { resolveWindowHeightVp } from '../../../common/WindowMetrics';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { SongInfoSheet } from '../../../components/SongInfoSheet';
import { SongSortSheet } from './SongSortSheet';
import { PlaylistSortSheet } from './PlaylistSortSheet';
import { QueueSheet } from './QueueSheet';
import { PlaybackSpeedSheet } from './PlaybackSpeedSheet';
import { ImportSheet } from './ImportSheet';
import { NasConnectionSheet } from './nas/NasConnectionSheet';
import { NasUploadSheet } from './nas/NasUploadSheet';
import { UploadTargetSheet } from './UploadTargetSheet';
import { NasUploadController } from '../../../service/nas/NasUploadController';
import { PlaylistNameSheet } from './PlaylistNameSheet';
import { PlaylistPickerSheet } from './PlaylistPickerSheet';
import { SongActionSheet } from './SongActionSheet';
import { SongMetaSheet } from './SongMetaSheet';
import { GroupSongsSheet } from './GroupSongsSheet';
import { LyricsApplySheet } from './LyricsApplySheet';
import { PlaylistEditSheet } from './PlaylistEditSheet';
import { SettingsFolderSheet } from '../../settings/SettingsSheets';
import { LibraryView, LyricsSubmenu, SheetKind } from '../../../common/library/LibraryTypes';
import { PlaylistPickerController } from '../../../viewmodel/controllers/PlaylistPickerController';
import { SongActionController } from '../SongActionController';
import { UploadActionController } from '../UploadActionController';
import { QUEUE_LIST_MIN_HEIGHT, QUEUE_SHEET_BOTTOM_RESERVE } from '../../../common/library/LibraryConstants';
import { SheetSession } from './SheetSession';

const IMPORT_SUB_ENTRY_SLIDE_MS: number = 300;

/** 弹层路由壳：按 SheetSession.active 选择内容，所有弹层共享同一份会话状态。 */
@ComponentV2
export struct SheetHostView {
  @Require @Param vm: PlayerViewModel;
  @Require @Param picker: PlaylistPickerController;
  @Param songActions: SongActionController = new SongActionController();
  @Require @Param session: SheetSession;
  @Param keyboardHeight: number = 0;
  /** 当前窗口高度（vp）：队列面板按窗口而非整块屏幕限高。 */
  @Param windowHeightVp: number = 0;
  @Param languageVersion: number = 0;
  @Param compactWide: boolean = false;
  @Param compactScreen: boolean = false;
  @Param safeTop: number = 0;
  @Param safeBottom: number = 0;
  /** 已登录且云同步开启时才显示上传入口。 */
  @Param cloudUploadAvailable: boolean = false;
  /** 上传到 NAS：已保存连接存在时显示入口，并共享上传面板控制器。 */
  @Param nasUploadAvailable: boolean = false;
  @Require @Param nasUpload: NasUploadController;
  @Require @Param uploadActions: UploadActionController;
  @Param currentSongId: string = '';
  @Param metaGroupSongs: Song[] = [];
  @Param sortMode: number = 0;
  @Param sortAscending: boolean = true;
  /** 仅专辑二级页显示“音轨号”排序项。 */
  @Param showTrackNumber: boolean = false;
  @Param nasSort: boolean = false;
  @Param playlistSortMode: number = 0;
  @Param playlistSortAscending: boolean = true;
  @Event onToggleSortDirection: () => void = () => {
  };
  @Event onSortSelect: (mode: SongSortMode, ascending: boolean) => void = () => {
  };
  @Event onPlaylistSortToggle: () => void = () => {
  };
  @Event onPlaylistSortSelect: (mode: number, ascending: boolean) => void = () => {
  };
  @Event onToast: (message: string, duration: number) => void = () => {
  };
  @Event onOpenMetaGroup: (mode: number, key: string) => void = () => {
  };
  /** 仅从导入菜单进入 WebDAV/同步文件夹时启用一次横向滑入；避免影响普通开关面板动画。 */
  @Local private importSubEntrySlide: boolean = false;
  @Local private importSubEntryOffset: string = '0%';
  private importSubEntryResetDebouncer: Debouncer = new Debouncer(IMPORT_SUB_ENTRY_SLIDE_MS + 50);

  aboutToDisappear(): void {
    this.importSubEntryResetDebouncer.cancel();
  }

  private scheduleImportSubEntryReset(): void {
    this.importSubEntryResetDebouncer.schedule(() => {
      this.importSubEntrySlide = false;
    });
  }

  private beginImportSubEntry(): void {
    this.importSubEntrySlide = true;
    this.importSubEntryOffset = '100%';
    this.scheduleImportSubEntryReset();
  }

  /** 自动切歌后歌词菜单跟随当前曲；普通歌曲操作面板仍保持打开时的歌曲。 */
  @Monitor('currentSongId')
  onCurrentSongIdChanged(): void {
    if (!this.session.lyricsMenu) {
      return;
    }
    const song: Song | undefined = this.vm.currentSong();
    if (song === undefined) {
      this.session.close();
      return;
    }
    if (this.session.actionSong !== undefined && this.session.actionSong.id === song.id) {
      return;
    }
    this.session.actionSong = song;
    this.session.lyricsSourceLoading = '';
  }

  private queueListHeight(): number {
    const maxHeight: number =
      resolveWindowHeightVp(this.windowHeightVp, this.getUIContext()) -
        this.safeTop - QUEUE_SHEET_BOTTOM_RESERVE;
    return Math.max(QUEUE_LIST_MIN_HEIGHT, maxHeight);
  }

  private actionSongId(): string {
    const song: Song | undefined = this.session.actionSong;
    return song !== undefined ? song.id : '';
  }

  private actionSongTitle(): string {
    const song: Song | undefined = this.session.actionSong;
    return song !== undefined ? I18n.displaySongTitle(song.title) : '';
  }

  private actionSongArtist(): string {
    const song: Song | undefined = this.session.actionSong;
    return song !== undefined ? I18n.displayArtist(song.artist) : '';
  }

  private actionSongCloudOnly(): boolean {
    const song: Song | undefined = this.session.actionSong;
    return song !== undefined ? song.cloudOnly : false;
  }

  private actionSongRemoteOnly(): boolean {
    const song: Song | undefined = this.session.actionSong;
    return song !== undefined ? song.remoteOnly : false;
  }

  private actionSongLocalOnlyUploadable(): boolean {
    return isLocalOnlyUploadable(this.session.actionSong, this.vm.cloudBadge);
  }

  private actionSongNasUploadable(): boolean {
    const song: Song | undefined = this.session.actionSong;
    return song !== undefined && isNasUploadableSong(song);
  }

  private openSongUploadTargets(): void {
    const song: Song | undefined = this.session.actionSong;
    if (song === undefined || song.id.length === 0) {
      return;
    }
    this.session.uploadTargetCloudEnabled = true;
    this.session.uploadTargetNasEnabled = true;
    this.session.uploadTargetSongId = song.id;
    this.session.show(SheetKind.UPLOAD_TARGET, SheetKind.NONE);
  }

  private infoSongRemoteOnly(): boolean {
    return this.session.infoSong.remoteOnly;
  }

  private infoSongIsDlna(): boolean {
    const connectionId: string = this.session.infoSong.remoteConnectionId;
    if (connectionId.length === 0) {
      return false;
    }
    const connections = this.vm.nasTabController.connections;
    for (let i = 0; i < connections.length; i++) {
      if (connections[i].id === connectionId) {
        return connections[i].protocol === PROTOCOL_DLNA;
      }
    }
    return false;
  }

  private infoSongConnectionName(): string {
    const connectionId: string = this.session.infoSong.remoteConnectionId;
    if (connectionId.length === 0) {
      return '';
    }
    for (let i = 0; i < this.vm.nasTabController.connections.length; i++) {
      if (this.vm.nasTabController.connections[i].id === connectionId) {
        return this.vm.nasTabController.connections[i].name;
      }
    }
    return '';
  }

  private metaSongTitle(): string {
    const song: Song | undefined = this.session.metaSong;
    return song !== undefined ? song.title : '';
  }

  private metaSongAlbum(): string {
    const song: Song | undefined = this.session.metaSong;
    return song !== undefined ? song.album : '';
  }

  private metaSongArtist(): string {
    const song: Song | undefined = this.session.metaSong;
    return song !== undefined ? song.artist : '';
  }

  private metaGroupTitle(): string {
    if (this.session.metaGroupKey.length === 0) {
      return '';
    }
    return this.session.metaGroupMode === LibraryView.ALBUMS
      ? I18n.displayAlbum(this.session.metaGroupKey)
      : I18n.displayArtist(this.session.metaGroupKey);
  }

  private playMetaGroupSong(song: Song): void {
    if (song.id === this.currentSongId) {
      this.vm.toggle();
      return;
    }
    this.vm.playSongById(song.id);
  }

  @Builder
  SongMetaBody() {
    if (this.session.metaSong === undefined) {
      Column()
        .width('100%')
        .height(1)
    } else {
      SongMetaSheet({
        songTitle: this.metaSongTitle(),
        albumName: this.metaSongAlbum(),
        artistName: this.metaSongArtist(),
        albumCount: this.session.metaAlbumCount,
        artistCount: this.session.metaArtistCount,
        onOpenAlbum: () => {
          this.onOpenMetaGroup(LibraryView.ALBUMS, this.session.metaAlbumKey);
        },
        onOpenArtist: () => {
          this.onOpenMetaGroup(LibraryView.ARTISTS, this.session.metaArtistKey);
        },
        onClose: () => {
          this.session.close();
        }
      })
    }
  }

  @Builder
  GroupSongsBody() {
    GroupSongsSheet({
      title: this.metaGroupTitle(),
      songs: this.metaGroupSongs,
      currentSongId: this.currentSongId,
      playing: this.vm.isPlaying,
      coverVersion: this.vm.coverVersion,
      languageVersion: this.languageVersion,
      onBack: () => {
        this.session.back();
      },
      onClose: () => {
        this.session.close();
      },
      onPlaySong: (song: Song) => {
        this.playMetaGroupSong(song);
      }
    })
  }

  @Builder
  SongActionsBody() {
    SongActionSheet({
      vm: this.vm,
      songId: this.actionSongId(),
      title: this.actionSongTitle(),
      artist: this.actionSongArtist(),
      lyricsMenu: this.session.lyricsMenu,
      lyricsMenuStandalone: this.session.lyricsMenuStandalone,
      lyricsSubmenu: this.session.lyricsSubmenu,
      lyricsSourceLoading: this.session.lyricsSourceLoading,
      lyricsSourceSignature: this.vm.lyricsSourceSignature,
      cloudOnly: this.actionSongCloudOnly(),
      remoteOnly: this.actionSongRemoteOnly(),
      cloudUploadAvailable: this.cloudUploadAvailable,
      nasUploadAvailable: this.nasUploadAvailable,
      cloudUploadLocalOnly: this.actionSongLocalOnlyUploadable(),
      nasUploadLocalOnly: this.actionSongNasUploadable(),
      removeFromPlaylist: this.session.actionPlaylistId.length > 0,
      desktopLyricSupported: this.vm.desktopLyricSupported,
      onClose: () => {
        this.session.close();
      },
      onBackLyrics: () => {
        this.session.lyricsMenu = false;
      },
      onNext: () => {
        this.songActions.playNext();
      },
      onAddToQueue: () => {
        this.songActions.addToQueue();
      },
      onAddToPlaylist: () => {
        this.songActions.addToPlaylist();
      },
      onRemoveFromPlaylist: () => {
        this.songActions.removeFromPlaylist();
      },
      onShare: () => {
        this.songActions.share();
      },
      onSaveAs: () => {
        this.songActions.saveAs();
      },
      onUploadCloud: () => {
        this.songActions.uploadCloud();
      },
      onUploadNas: () => {
        this.songActions.uploadNas();
      },
      onUploadMenu: () => {
        this.openSongUploadTargets();
      },
      onDownloadCloud: () => {
        this.songActions.downloadCloud();
      },
      onDownloadImport: () => {
        this.songActions.downloadNasImport();
      },
      onOpenInfo: () => {
        this.songActions.info();
      },
      onBlock: () => {
        this.songActions.requestBlock();
      },
      onDelete: () => {
        this.songActions.requestDelete();
      },
      onPickLocalLyrics: () => {
        this.songActions.pickLocalLyrics();
      },
      onPickLyricsSource: (source: string) => {
        this.songActions.searchLyricsSource(source);
      },
      onClearLyrics: () => {
        this.songActions.clearLyrics();
      },
      onLyricsSubmenuChange: (submenu: LyricsSubmenu) => {
        this.session.lyricsSubmenu = submenu;
      },
      onSetDesktopLyricEnabled: (enabled: boolean): void => {
        this.vm.setDesktopLyricEnabled(enabled);
      },
      onSetLyricsTranslationEnabled: (enabled: boolean): void => {
        this.vm.setLyricsTranslationEnabled(enabled);
      },
      onSetLyricsRomajiEnabled: (enabled: boolean): void => {
        this.vm.setLyricsRomajiEnabled(enabled);
      },
      onSetLyricsOffset: (offsetMs: number): boolean => this.songActions.setLyricsOffset(offsetMs),
      onToast: (message: string) => {
        this.onToast(message, TOAST_DEFAULT_MS);
      }
    })
  }

  @Builder
  SongInfoBody() {
    SongInfoSheet({
      vm: this.vm,
      songId: this.session.infoSong.id,
      title: this.session.infoSong.title,
      artist: this.session.infoSong.artist,
      album: this.session.infoSong.album,
      filePath: this.session.infoSong.filePath,
      sourcePath: this.session.infoSong.sourcePath,
      coverPath: this.session.infoSong.coverPath,
      initialDurationMs: this.session.infoSong.durationMs,
      initialFileSize: this.session.infoSong.size,
      playCount: this.vm.playCount(this.session.infoSong.id),
      cloudOnly: this.session.infoSong.cloudOnly,
      remoteOnly: this.infoSongRemoteOnly(),
      dlnaConnection: this.infoSongIsDlna(),
      nasConnectionName: this.infoSongConnectionName(),
      loudnessGainDb: this.session.infoSong.id === this.vm.currentLoudnessSongId
        ? this.vm.currentLoudnessGainDb : this.session.infoSong.loudnessGainDb,
      loudnessPeak: this.session.infoSong.id === this.vm.currentLoudnessSongId
        ? this.vm.currentLoudnessPeak : this.session.infoSong.loudnessPeak,
      loudnessReady: this.session.infoSong.id === this.vm.currentLoudnessSongId
        ? this.vm.currentLoudnessReady : this.session.infoSong.loudnessReady,
      loudnessSource: this.session.infoSong.id === this.vm.currentLoudnessSongId
        ? this.vm.currentLoudnessSource : this.session.infoSong.loudnessSource,
      showBack: this.session.parent === SheetKind.SONG_ACTIONS,
      onBack: () => {
        this.session.lyricsMenu = false;
        this.session.show(SheetKind.SONG_ACTIONS, SheetKind.NONE);
      },
      onRefreshCover: () => this.vm.covers.refreshCover(this.session.infoSong.id),
      onClose: () => {
        this.session.close();
      }
    })
  }

  build() {
    if (this.session.active === SheetKind.SORT) {
      SongSortSheet({
        sortMode: this.sortMode,
        ascending: this.sortAscending,
        showTrackNumber: this.showTrackNumber,
        nasSort: this.nasSort,
        onClose: () => {
          this.session.close();
        },
        onToggleDirection: () => {
          this.onToggleSortDirection();
        },
        onSelect: (mode: SongSortMode, ascending: boolean) => {
          this.onSortSelect(mode, ascending);
          this.session.close();
        }
      })
    } else if (this.session.active === SheetKind.PLAYLIST_SORT) {
      PlaylistSortSheet({
        sortMode: this.playlistSortMode,
        ascending: this.playlistSortAscending,
        onClose: () => {
          this.session.close();
        },
        onToggleDirection: () => {
          this.onPlaylistSortToggle();
        },
        onSelect: (mode: number, ascending: boolean) => {
          this.onPlaylistSortSelect(mode, ascending);
        }
      })
    } else if (this.session.active === SheetKind.QUEUE) {
      QueueSheet({
        vm: this.vm,
        currentSongId: this.currentSongId,
        listHeight: this.queueListHeight(),
        languageVersion: this.languageVersion,
        onClose: () => {
          this.session.close();
        },
        onClear: () => {
          if (this.vm.isNasPlayback()) {
            this.vm.clearNasQueueByUser();
          } else {
            this.vm.clearPlayQueueByUser();
          }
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
    } else if (this.session.active === SheetKind.SPEED) {
      PlaybackSpeedSheet({
        currentSpeed: this.vm.playbackSpeed,
        onClose: () => {
          this.session.close();
        },
        onSelect: (speed: number) => {
          this.vm.setPlaybackSpeed(speed);
        }
      })
    } else if (this.session.active === SheetKind.IMPORT) {
      Column() {
        ImportSheet({
          folderSupported: this.vm.musicFolderRegistry.canPickMusicFolder(),
          onClose: () => {
            this.session.close();
          },
          onImportFiles: () => {
            if (this.vm.isImporting || this.vm.musicFolderSyncing) {
              this.onToast(I18n.t('import_in_progress'), TOAST_DEFAULT_MS);
              return;
            }
            this.session.close();
            this.vm.importer.importSongs();
          },
          onImportFolder: () => {
            if (this.vm.isImporting || this.vm.musicFolderSyncing) {
              this.onToast(I18n.t('import_in_progress'), TOAST_DEFAULT_MS);
              return;
            }
            if (!this.vm.musicFolderRegistry.canPickMusicFolder()) {
              this.onToast(I18n.t('folder_unsupported'), TOAST_DEFAULT_MS);
              return;
            }
            this.session.close();
            this.vm.musicFolderRegistry.addMusicFolder();
          },
          onOpenNasConnections: () => {
            if (this.vm.isImporting || this.vm.musicFolderSyncing) {
              this.onToast(I18n.t('import_in_progress'), TOAST_DEFAULT_MS);
              return;
            }
            this.beginImportSubEntry();
            this.session.show(SheetKind.NAS_CONNECTIONS, SheetKind.NONE);
          },
          onSyncFolder: () => {
            if (this.vm.isImporting || this.vm.musicFolderSyncing) {
              this.onToast(I18n.t('import_in_progress'), TOAST_DEFAULT_MS);
              return;
            }
            this.beginImportSubEntry();
            this.session.show(SheetKind.SYNC_FOLDERS, SheetKind.NONE);
          }
        })
      }
      .width('100%')
      .transition(this.importSubEntrySlide
        ? TransitionEffect.move(TransitionEdge.START).animation({
          duration: IMPORT_SUB_ENTRY_SLIDE_MS,
          curve: Theme.EASE
        })
        : TransitionEffect.IDENTITY)
    } else if (this.session.active === SheetKind.UPLOAD_TARGET) {
      UploadTargetSheet({
        showCloud: this.cloudUploadAvailable,
        cloudEnabled: this.session.uploadTargetCloudEnabled,
        nasConnections: this.vm.nasTabController.connections,
        nasEnabled: this.session.uploadTargetNasEnabled,
        windowHeightVp: this.windowHeightVp,
        onClose: () => {
          this.session.close();
        },
        onPickCloud: () => {
          const songId: string = this.session.uploadTargetSongId;
          this.session.close();
          this.uploadActions.uploadMenuCloud(songId);
        },
        onPickNas: (connectionId: string) => {
          const songId: string = this.session.uploadTargetSongId;
          this.uploadActions.uploadMenuNas(songId, connectionId);
        },
        onToast: (message: string) => {
          this.onToast(message, TOAST_DEFAULT_MS);
        }
      })
    } else if (this.session.active === SheetKind.NAS_UPLOAD) {
      NasUploadSheet({
        controller: this.nasUpload,
        songIds: this.session.uploadSongIds,
        targetConnectionId: this.session.uploadTargetConnectionId,
        returnToUploadTargets: this.session.parent === SheetKind.UPLOAD_TARGET,
        keyboardHeight: this.keyboardHeight,
        windowHeightVp: this.windowHeightVp,
        onBackToUploadTargets: () => {
          this.session.backToUploadTargets();
        },
        onClose: () => {
          this.session.close();
        }
      })
    } else if (this.session.active === SheetKind.NAS_CONNECTIONS) {
      Column() {
        NasConnectionSheet({
          controller: this.vm.nasLibraryController,
          languageVersion: this.languageVersion,
          keyboardHeight: this.keyboardHeight,
          onClose: () => {
            this.session.close();
          }
        })
      }
      .width('100%')
      .translate({ x: this.importSubEntryOffset })
      .onAppear(() => {
        this.getUIContext().animateTo({
          duration: IMPORT_SUB_ENTRY_SLIDE_MS,
          curve: Theme.EASE
        }, () => {
          this.importSubEntryOffset = '0%';
        });
      })
    } else if (this.session.active === SheetKind.SYNC_FOLDERS) {
      Column() {
        SettingsFolderSheet({
          vm: this.vm,
          safeBottom: this.safeBottom,
          languageVersion: this.languageVersion,
          showBack: true,
          onClose: () => {
            this.session.close();
          }
        })
      }
      .width('100%')
      .translate({ x: this.importSubEntryOffset })
      .onAppear(() => {
        this.getUIContext().animateTo({
          duration: IMPORT_SUB_ENTRY_SLIDE_MS,
          curve: Theme.EASE
        }, () => {
          this.importSubEntryOffset = '0%';
        });
      })
    } else if (this.session.active === SheetKind.PLAYLIST_NAME) {
      PlaylistNameSheet({
        picker: this.picker,
        renaming: this.picker.renamingPlaylistId.length > 0,
        subtitle: this.picker.pendingAddSongs
          ? I18n.plural('new_playlist_selection', this.picker.pickerSongIds.length) : '',
        keyboardHeight: this.keyboardHeight,
        onCancel: () => {
          this.picker.cancelPlaylistNameSheet();
        },
        onConfirm: () => {
          this.picker.confirmPlaylistName();
        }
      })
    } else if (this.session.active === SheetKind.PLAYLIST_PICKER) {
      PlaylistPickerSheet({
        vm: this.vm,
        selectedCount: this.picker.pickerSongIds.length,
        showBack: this.session.parent === SheetKind.SONG_ACTIONS ||
          this.session.parent === SheetKind.QUEUE,
        languageVersion: this.languageVersion,
        onBack: () => {
          const parent: SheetKind = this.session.parent;
          this.picker.pickerSongIds = [];
          this.session.lyricsMenu = false;
          this.session.show(parent === SheetKind.QUEUE ? SheetKind.QUEUE : SheetKind.SONG_ACTIONS,
            SheetKind.NONE);
        },
        onClose: () => {
          this.picker.pickerSongIds = [];
          this.session.close();
        },
        onNewPlaylist: () => {
          this.picker.openPlaylistNameSheet(true);
        },
        onPick: (playlistId: string) => {
          this.picker.addSelectedToPlaylist(playlistId);
        }
      })
    } else if (this.session.active === SheetKind.SONG_ACTIONS) {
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
    } else if (this.session.active === SheetKind.SONG_INFO) {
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
    } else if (this.session.active === SheetKind.SONG_META) {
      this.SongMetaBody()
    } else if (this.session.active === SheetKind.GROUP_SONGS) {
      this.GroupSongsBody()
    } else if (this.session.active === SheetKind.EDIT_PLAYLIST) {
      PlaylistEditSheet({
        vm: this.vm,
        picker: this.picker,
        languageVersion: this.languageVersion,
        keyboardHeight: this.keyboardHeight,
        onClose: () => {
          this.picker.closeSongPicker();
        },
        onConfirm: () => {
          this.picker.confirmSongPicker();
        }
      })
    } else if (this.session.active === SheetKind.LYRICS_APPLY) {
      LyricsApplySheet({
        vm: this.vm,
        fileUri: this.session.lyricsApplyUri,
        fileName: this.session.lyricsApplyFileName,
        currentSongId: this.currentSongId,
        coverVersion: this.vm.coverVersion,
        languageVersion: this.languageVersion,
        keyboardHeight: this.keyboardHeight,
        onApplied: () => {
          this.session.close();
        },
        onClose: () => {
          this.session.close();
        }
      })
    } else {
      Column()
        .width('100%')
        .height(1)
    }
  }
}
