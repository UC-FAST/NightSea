import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { PinyinHelper } from '../../../common/PinyinHelper';
import { Song } from '../../../model/Song';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { GripState, gripState } from '../../../viewmodel/GripState';
import { ArrayDataSource } from '../../../common/ArrayDataSource';
import { EmptyStateView } from '../../../components/EmptyStateView';
import { GridSurface } from '../../../components/GridSurface';
import { SongEntryView } from './SongEntryView';
import { AlphabetIndexHost } from '../../../components/library/AlphabetIndexHost';
import { LibrarySelection } from '../../../viewmodel/LibrarySelection';
import { SongActionController } from '../SongActionController';
import { IndexTouchController } from '../IndexTouchController';
import { GRID_GAP, INDEX_SLIDE_MS, SONG_ROW_INDEX_GAP } from '../../../common/library/LibraryConstants';
import { EMPTY_STATE_TOP_PADDING } from '../../../common/LayoutConstants';
import { sourceFilterIconName } from '../../../common/library/LibraryTypes';

@ComponentV2
export struct CategoryDetailView {
  @Require @Param vm: PlayerViewModel;
  @Require @Param selection: LibrarySelection;
  @Param songActions: SongActionController = new SongActionController();
  @Param indexTouch: IndexTouchController = new IndexTouchController();
  @Param mode: number = 0;
  @Param detailSource: ArrayDataSource<Song> = new ArrayDataSource<Song>();
  @Param detailScroller: ListScroller = new ListScroller();
  @Param restoreIndex: number = 0;
  @Param listRowsLayout: boolean = true;
  @Param paddingRight: number = Theme.PAGE_PADDING;
  @Param columnsTemplate: string = '1fr';
  @Param rowsGap: number = 0;
  @Param contentEndOffset: number = 0;
  @Param refreshing: boolean = false;
  @Param songCount: number = 0;
  @Param hasSongsNoSource: boolean = false;
  @Param sourceFilter: number = 0;
  @Param cloudSourceFilterAvailable: boolean = false;
  @Param searching: boolean = false;
  @Param playlistDetail: boolean = false;
  @Param hasHiddenCloudSongs: boolean = false;
  @Param letters: string[] = [];
  @Param selectedLetter: string = '';
  @Param coverSize: number = 160;
  /** NAS 元数据回写版本：变化时驱动行参数重新读取原地更新的 Song 字段。 */
  @Param contentRevision: number = 0;
  @Param languageVersion: number = 0;
  @Param layoutEpoch: number = 0;
  /** 远端目录连接/列目录期间显示标准加载态，避免闪现空页。 */
  @Param loading: boolean = false;
  /** 覆盖最终空态标题；空串时沿用「暂无歌曲」。 */
  @Param emptyTitle: string = '';
  /** 是否显示行尾操作（收藏/更多）；远端文件夹行由 isSongSelectable 关闭。 */
  @Param showRowActions: boolean = true;
  /** 是否显示收藏按钮；在线音频只显示更多。 */
  @Param showFavoriteActions: boolean = true;
  /** 收藏歌单版本：收藏切换后驱动详情歌曲行心形重建。 */
  /** 封面版本：云端/联网封面落盘后驱动详情歌曲行重建。 */
  @Event isCurrentSong: (song: Song) => boolean = (song: Song): boolean => false;
  @Event isHighlightedSong: (song: Song) => boolean = (song: Song): boolean => false;
  @Event onClearSearch: () => void = () => {
  };
  @Event onShowAllSource: () => void = () => {
  };
  @Event onAddSongs: () => void = () => {
  };
  @Event onRefresh: () => void = () => {
  };
  @Event onVisibleRange: (first: number, last: number) => void = () => {
  };
  @Event onPlaySong: (song: Song) => void = () => {
  };
  @Event onLongPressSong: (song: Song) => void = () => {
  };
  /** 行前置图标：远端文件夹返回 folder，本地歌曲为空。 */
  @Event leadingIconForSong: (song: Song) => string = (song: Song): string => '';
  /** 是否允许进入多选；远端文件夹返回 false。 */
  @Event isSongSelectable: (song: Song) => boolean = (song: Song): boolean => true;
  @Local private grip: GripState = gripState;
  @Local private indexDisplayOnLeft: boolean = gripState.isLeft();

  @Monitor('grip.holdingSide')
  onGripSideChanged(): void {
    if (!this.indexBarVisible()) {
      this.indexDisplayOnLeft = this.grip.isLeft();
    }
  }

  private indexBarVisible(): boolean {
    return this.letters.length > 0;
  }

  private reserveIndexSpace(): boolean {
    return this.letters.length > 0;
  }

  private indexSidePadding(): number {
    return this.paddingRight + (this.reserveIndexSpace() ? SONG_ROW_INDEX_GAP : 0);
  }

  private isFavoriteForUi(songId: string): boolean {
    return this.vm.isFavoriteForUi(songId);
  }

  private showNasBadge(song: Song): boolean {
    return song.onlineOnly && this.leadingIconForSong(song).length === 0;
  }

  private coverVersionForUi(): number {
    return this.vm.coverVersion;
  }

  private confirmCancelDownload(song: Song): void {
    this.getUIContext().showAlertDialog({
      title: I18n.t('webdav_cancel_download'),
      message: I18n.t('webdav_cancel_download_message', I18n.displaySongTitle(song.title)),
      autoCancel: true,
      primaryButton: {
        value: I18n.t('webdav_continue_download'),
        action: () => {
        }
      },
      secondaryButton: {
        value: I18n.t('webdav_cancel_download'),
        fontColor: Theme.DANGER,
        action: () => {
          this.vm.nasImporter.cancelDownload();
        }
      }
    });
  }

  @Builder
  SongItem(song: Song) {
    SongEntryView({
      songId: song.id,
      title: song.title,
      artist: song.artist,
      album: song.album,
      coverPath: song.coverPath,
      coverVersion: this.coverVersionForUi(),
      contentRevision: this.contentRevision,
      coverSize: this.coverSize,
      leadingIcon: this.leadingIconForSong(song),
      grid: !this.listRowsLayout,
      isCurrent: this.isCurrentSong(song),
      playing: this.vm.isPlaying,
      highlighted: this.isHighlightedSong(song),
      selectable: this.selection.manageMode && this.isSongSelectable(song),
      isFavorite: this.isFavoriteForUi(song.id),
      showActions: this.showRowActions && this.isSongSelectable(song),
      showFavorite: this.showFavoriteActions,
      moreAlignRight: this.listRowsLayout,
      cloudState: this.vm.cloudLibrary.cloudSyncBadgeState(song, this.vm.cloudBadge),
      nasOnline: this.showNasBadge(song),
      downloading: this.vm.cloudLibrary.isCloudSongDownloading(song.id),
      nasDownloadProgress: this.vm.nasImporter.downloadProgressForSong(song),
      nasDownloadQueued: this.vm.nasImporter.isSongQueued(song),
      nasDownloadImporting: this.vm.nasImporter.isSongImporting(song),
      nasDownloadCompleted: this.vm.nasImporter.isSongCompleted(song),
      selected: this.selection.isSelected(song.id),
      disabledRow: this.selection.manageMode && !this.isSongSelectable(song),
      onFavorite: () => {
        this.vm.toggleFavorite(song.id);
      },
      onMore: () => {
        this.songActions.open(song);
      },
      onLongPress: () => {
        if (this.isSongSelectable(song)) {
          this.onLongPressSong(song);
        }
      },
      onTap: () => {
        if (this.selection.manageMode) {
          if (this.isSongSelectable(song)) {
            this.selection.toggle(song.id);
          }
          return;
        }
        if (this.vm.nasImporter.downloadProgressForSong(song) >= 0) {
          this.confirmCancelDownload(song);
          return;
        }
        this.onPlaySong(song);
      }
    })
  }

  build() {
    Column() {
      if (this.loading) {
        Column() {
          LoadingProgress()
            .width(Theme.SPINNER_SIZE_LARGE)
            .height(Theme.SPINNER_SIZE_LARGE)
            .color(Theme.ACCENT)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.songCount === 0) {
        if (this.searching) {
          EmptyStateView({
            iconName: 'search',
            title: I18n.t('no_matching_song_title'),
            actionLabel: I18n.t('clear_search'),
            fill: false,
            topPadding: EMPTY_STATE_TOP_PADDING,
            compact: true,
            onAction: () => {
              this.onClearSearch();
            }
          })
        } else if (!this.cloudSourceFilterAvailable && (!this.playlistDetail || this.hasHiddenCloudSongs)) {
          EmptyStateView({
            iconName: 'cloud-off',
            title: I18n.t('cloud_sync_turned_off'),
            compact: true
          })
        } else if (this.sourceFilter !== 0 && this.hasSongsNoSource) {
          EmptyStateView({
            iconName: sourceFilterIconName(this.sourceFilter),
            title: I18n.t('source_filter_empty'),
            actionLabel: I18n.t('source_show_all'),
            actionIcon: 'refresh',
            compact: true,
            onAction: () => {
              this.onShowAllSource();
            }
          })
        } else if (this.playlistDetail) {
          EmptyStateView({
            iconName: 'playlist',
            title: I18n.t('playlist_empty_title'),
            actionLabel: I18n.t('add_songs'),
            actionIcon: 'plus',
            compact: true,
            onAction: () => {
              this.onAddSongs();
            }
          })
        } else {
          EmptyStateView({
            iconName: 'music',
            title: this.emptyTitle.length > 0 ? this.emptyTitle : I18n.t('no_songs_title'),
            compact: true
          })
        }
      } else {
        Stack({ alignContent: this.indexDisplayOnLeft ? Alignment.TopStart : Alignment.TopEnd }) {
          GridSurface({
            scroller: this.detailScroller,
            restoreIndex: this.restoreIndex,
            pullToRefresh: true,
            paddingTop: 0,
            paddingAnimationMs: this.indexBarVisible() ? INDEX_SLIDE_MS : 0,
            paddingLeft: this.indexDisplayOnLeft ? this.indexSidePadding() : Theme.PAGE_PADDING,
            paddingRight: this.indexDisplayOnLeft ? Theme.PAGE_PADDING : this.indexSidePadding(),
            columnsTemplate: this.columnsTemplate,
            columnsGap: GRID_GAP,
            rowsGap: this.rowsGap,
            contentEndOffset: this.contentEndOffset,
            refreshing: this.refreshing,
            showRefreshIndicator: true,
            onRefresh: () => {
              this.onRefresh();
            },
            onScrollStart: () => {
              this.vm.covers.setCoverRestorePaused(true);
            },
            onScrollStop: () => {
              this.vm.covers.setCoverRestorePaused(false);
            },
            onScrollIndex: (first: number, last: number) => {
              this.onVisibleRange(first, last);
              if (this.indexTouch.isTouching() || this.indexTouch.isScrollGuarded() ||
                this.letters.length === 0) {
                return;
              }
              if (first < 0 || first >= this.detailSource.totalCount()) {
                return;
              }
              const song: Song = this.detailSource.getData(first);
              if (song === undefined) {
                return;
              }
              this.indexTouch.scheduleActiveLetter(this.mode, PinyinHelper.initial(song.title));
            }
          }) {
            LazyForEach(this.detailSource, (song: Song, index: number) => {
              GridItem() {
                this.SongItem(song)
              }
            }, (song: Song, index: number) =>
              `${this.mode}-${song.id}-${index}-${this.languageVersion}-${this.layoutEpoch}`)
          }

          if (this.indexBarVisible()) {
            AlphabetIndexHost({
              targetOnLeft: this.grip.isLeft(),
              contextKey: 'detail-' + this.mode,
              letters: this.letters,
              selectedLetter: this.selectedLetter,
              onSelect: (letter: string) => {
                this.indexTouch.onSelect(this.mode, letter, true);
              },
              onIndexTouch: (event: TouchEvent) => {
                this.indexTouch.onTouch(event);
              },
              onDisplaySideChange: (onLeft: boolean) => {
                this.indexDisplayOnLeft = onLeft;
              }
            })
          }
        }
        .layoutWeight(1)
        .width('100%')
      }
    }
    .layoutWeight(1)
    .width('100%')
  }
}
