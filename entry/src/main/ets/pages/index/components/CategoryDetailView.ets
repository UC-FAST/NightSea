import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { PinyinHelper } from '../../../common/PinyinHelper';
import { Song } from '../../../model/Song';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { GripState, gripState } from '../../../viewmodel/GripState';
import { ArrayDataSource } from '../../../common/ArrayDataSource';
import { EmptyStateView } from '../../../components/EmptyStateView';
import { GridSurface } from '../../../components/GridSurface';
import { PlayAllHeader } from '../../../components/PlayAllHeader';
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
  @Param languageVersion: number = 0;
  @Param layoutEpoch: number = 0;
  /** 收藏歌单版本：收藏切换后驱动详情歌曲行心形重建。 */
  /** 封面版本：云端/联网封面落盘后驱动详情歌曲行重建。 */
  @Event isCurrentSong: (song: Song) => boolean = (song: Song): boolean => false;
  @Event isHighlightedSong: (song: Song) => boolean = (song: Song): boolean => false;
  @Event onCycleSource: () => void = () => {
  };
  @Event onPlayAll: () => void = () => {
  };
  @Event onSort: () => void = () => {
  };
  @Event onManage: () => void = () => {
  };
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
  @Local private grip: GripState = gripState;
  @Local private indexDisplayOnLeft: boolean = gripState.isLeft();

  @Monitor('grip.holdingSide')
  onGripSideChanged(): void {
    if (!this.indexBarVisible()) {
      this.indexDisplayOnLeft = this.grip.isLeft();
    }
  }

  private indexBarVisible(): boolean {
    return !this.selection.manageMode && this.letters.length > 0;
  }

  private indexSidePadding(): number {
    return this.paddingRight + (this.indexBarVisible() ? SONG_ROW_INDEX_GAP : 0);
  }

  private isFavoriteForUi(songId: string): boolean {
    return this.vm.isFavoriteForUi(songId);
  }

  private coverVersionForUi(): number {
    return this.vm.coverVersion;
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
      coverSize: this.coverSize,
      grid: !this.listRowsLayout,
      isCurrent: this.isCurrentSong(song),
      playing: this.vm.isPlaying,
      highlighted: this.isHighlightedSong(song),
      selectable: this.selection.manageMode,
      isFavorite: this.isFavoriteForUi(song.id),
      showActions: true,
      moreAlignRight: this.listRowsLayout,
      cloudState: this.vm.cloudLibrary.cloudSyncBadgeState(song, this.vm.cloudBadge),
      downloading: this.vm.cloudLibrary.isCloudSongDownloading(song.id),
      selected: this.selection.isSelected(song.id),
      onFavorite: () => {
        this.vm.toggleFavorite(song.id);
      },
      onMore: () => {
        this.songActions.open(song);
      },
      onLongPress: () => {
        this.onLongPressSong(song);
      },
      onTap: () => {
        if (this.selection.manageMode) {
          this.selection.toggle(song.id);
        } else {
          this.onPlaySong(song);
        }
      }
    })
  }

  build() {
    Column() {
      if (!this.selection.manageMode) {
        PlayAllHeader({
          playAllText: I18n.t('play_all_count', this.songCount),
          showSort: true,
          showSource: this.cloudSourceFilterAvailable,
          sourceFilter: this.sourceFilter,
          onSource: () => {
            this.onCycleSource();
          },
          onPlayAll: () => {
            this.onPlayAll();
          },
          onSort: () => {
            this.onSort();
          },
          onManage: () => {
            this.onManage();
          }
        })
      }

      if (this.songCount === 0) {
        if (this.searching) {
          if (this.playlistDetail) {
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
          } else {
            EmptyStateView({
              iconName: 'music',
              title: I18n.t('no_songs_title'),
              compact: true
            })
          }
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
            title: I18n.t('no_songs_title'),
            compact: true
          })
        }
      } else {
        Stack({ alignContent: this.indexDisplayOnLeft ? Alignment.TopStart : Alignment.TopEnd }) {
          GridSurface({
            scroller: this.detailScroller,
            restoreIndex: this.restoreIndex,
            pullToRefresh: true,
            paddingTop: this.selection.manageMode && !this.listRowsLayout ? Theme.PAGE_PADDING : 0,
            paddingAnimationMs: this.indexBarVisible() ? INDEX_SLIDE_MS : 0,
            paddingLeft: this.indexDisplayOnLeft ? this.indexSidePadding() : Theme.PAGE_PADDING,
            paddingRight: this.indexDisplayOnLeft ? Theme.PAGE_PADDING : this.indexSidePadding(),
            columnsTemplate: this.columnsTemplate,
            columnsGap: GRID_GAP,
            rowsGap: this.rowsGap,
            contentEndOffset: this.contentEndOffset,
            refreshing: this.refreshing,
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
