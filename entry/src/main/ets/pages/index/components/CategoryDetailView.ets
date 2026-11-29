import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { PinyinHelper } from '../../../common/PinyinHelper';
import { Song } from '../../../model/Song';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { ArrayDataSource } from '../../../common/ArrayDataSource';
import { EmptyStateView } from '../../../components/EmptyStateView';
import { GridSurface } from '../../../components/GridSurface';
import { PlayAllHeader } from '../../../components/PlayAllHeader';
import { SongEntryView } from './SongEntryView';
import { AlphabetIndexBar } from '../../../components/library/AlphabetIndexBar';
import { LibrarySelection } from '../../../viewmodel/LibrarySelection';
import { SongActionController } from '../SongActionController';
import { IndexTouchController } from '../IndexTouchController';
import { GRID_GAP } from '../../../common/library/LibraryConstants';
import { EMPTY_STATE_TOP_PADDING } from '../../../common/LayoutConstants';
import { sourceFilterIconName } from '../../../common/library/LibraryTypes';

@Component
export struct CategoryDetailView {
  @ObjectLink vm: PlayerViewModel;
  @ObjectLink selection: LibrarySelection;
  songActions: SongActionController = new SongActionController();
  indexTouch: IndexTouchController = new IndexTouchController();
  mode: number = 0;
  detailSource: ArrayDataSource<Song> = new ArrayDataSource<Song>();
  detailScroller: ListScroller = new ListScroller();
  restoreIndex: number = 0;
  @Prop listRowsLayout: boolean = true;
  @Prop paddingRight: number = Theme.PAGE_PADDING;
  @Prop columnsTemplate: string = '1fr';
  @Prop rowsGap: number = 0;
  @Prop contentEndOffset: number = 0;
  @Link refreshing: boolean;
  @Prop songCount: number = 0;
  @Prop hasSongsNoSource: boolean = false;
  @Prop sourceFilter: number = 0;
  @Prop cloudSourceFilterAvailable: boolean = false;
  @Prop searching: boolean = false;
  @Prop playlistDetail: boolean = false;
  @Prop letters: string[] = [];
  @Prop selectedLetter: string = '';
  @Prop coverSize: number = 160;
  @Prop languageVersion: number = 0;
  @Prop layoutEpoch: number = 0;
  /** 收藏歌单版本：收藏切换后驱动详情歌曲行心形重建。 */
  @StorageProp('playlistVersion') private playlistVersionMirror: number = 0;
  /** 封面版本：云端/联网封面落盘后驱动详情歌曲行重建。 */
  @StorageProp('coverVersion') private coverVersionMirror: number = 0;
  isCurrentSong: (song: Song) => boolean = (song: Song): boolean => false;
  isHighlightedSong: (song: Song) => boolean = (song: Song): boolean => false;
  onCycleSource: () => void = () => {
  };
  onPlayAll: () => void = () => {
  };
  onSort: () => void = () => {
  };
  onManage: () => void = () => {
  };
  onClearSearch: () => void = () => {
  };
  onShowAllSource: () => void = () => {
  };
  onAddSongs: () => void = () => {
  };
  onRefresh: () => void = () => {
  };
  onVisibleRange: (first: number, last: number) => void = () => {
  };
  onPlaySong: (song: Song) => void = () => {
  };
  onLongPressSong: (song: Song) => void = () => {
  };

  private isFavoriteForUi(songId: string): boolean {
    if (this.playlistVersionMirror < 0) {
      return false;
    }
    return this.vm.isFavorite(songId);
  }

  private coverVersionForUi(): number {
    if (this.coverVersionMirror < 0) {
      return 0;
    }
    return this.coverVersionMirror;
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
      cloudState: this.vm.cloudLibrary.cloudSyncBadgeState(song),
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
        } else if (!this.cloudSourceFilterAvailable) {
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
        Stack({ alignContent: Alignment.TopEnd }) {
          GridSurface({
            scroller: this.detailScroller,
            restoreIndex: this.restoreIndex,
            pullToRefresh: true,
            paddingTop: this.selection.manageMode && !this.listRowsLayout ? Theme.PAGE_PADDING : 0,
            paddingRight: this.paddingRight,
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

          if (!this.selection.manageMode && this.letters.length > 0) {
            AlphabetIndexBar({
              letters: this.letters,
              selectedLetter: this.selectedLetter,
              onSelect: (letter: string) => {
                this.indexTouch.onSelect(this.mode, letter, true);
              },
              onIndexTouch: (event: TouchEvent) => {
                this.indexTouch.onTouch(event);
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
