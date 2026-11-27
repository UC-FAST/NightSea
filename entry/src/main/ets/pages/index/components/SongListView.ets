import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { Song } from '../../../model/Song';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { ArrayDataSource } from '../../../common/ArrayDataSource';
import { GridSurface } from '../../../components/GridSurface';
import { SongEntryView } from './SongEntryView';
import { CollectionRow } from '../../../components/CollectionRow';
import { CollectionCard } from '../../../components/CollectionCard';
import { AlphabetIndexBar } from '../../../components/library/AlphabetIndexBar';
import { LibrarySelection } from '../LibrarySelection';
import { SongActionController } from '../SongActionController';
import { IndexTouchController } from '../IndexTouchController';
import { LibraryView, SongGroup } from '../LibraryTypes';
import { GRID_GAP } from '../LibraryConstants';

@Component
export struct SongListView {
  @ObjectLink vm: PlayerViewModel;
  @ObjectLink selection: LibrarySelection;
  songActions: SongActionController = new SongActionController();
  indexTouch: IndexTouchController = new IndexTouchController();
  mode: number = 0;
  songsSource: ArrayDataSource<Song> = new ArrayDataSource<Song>();
  groupSource: ArrayDataSource<SongGroup> = new ArrayDataSource<SongGroup>();
  scroller: ListScroller = new ListScroller();
  @Prop restoreIndex: number = 0;
  hintText: string = '';
  @Prop listRowsLayout: boolean = true;
  @Prop paddingTop: number = 0;
  @Prop paddingRight: number = Theme.PAGE_PADDING;
  @Prop columnsTemplate: string = '1fr';
  @Prop rowsGap: number = 0;
  contentEndOffset: number = 0;
  @Prop layoutVersion: number = 0;
  @Prop layoutSwitching: boolean = false;
  @Link refreshing: boolean;
  @Link gridWidth: number;
  letters: string[] = [];
  selectedLetter: string = '';
  @Prop coverSize: number = 160;
  @Prop languageVersion: number = 0;
  /** 收藏歌单版本：收藏切换后驱动行/网格卡片的心形重建。 */
  @StorageProp('playlistVersion') private playlistVersionMirror: number = 0;
  /** 封面版本：云端/联网封面落盘后驱动行/网格卡片重建。 */
  @StorageProp('coverVersion') private coverVersionMirror: number = 0;
  isCurrentSong: (song: Song) => boolean = (song: Song): boolean => false;
  isHighlightedSong: (song: Song) => boolean = (song: Song): boolean => false;
  getGroupKey: (group: SongGroup) => string = (group: SongGroup): string => group.key;
  onPullRefresh: () => void = () => {
  };
  onVisibleRange: (first: number, last: number) => void = () => {
  };
  onTapSong: (song: Song) => void = () => {
  };
  onLongPressSong: (song: Song) => void = () => {
  };
  onFavoriteSong: (song: Song) => void = () => {
  };
  onMoreSong: (song: Song) => void = () => {
  };
  onTapGroup: (group: SongGroup) => void = () => {
  };
  onIndexSelect: (letter: string) => void = () => {
  };
  onIndexTouch: (event: TouchEvent) => void = () => {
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
      title: song.title,
      artist: song.artist,
      album: song.album,
      coverPath: song.coverPath,
      coverVersion: this.coverVersionForUi(),
      coverSize: this.coverSize,
      grid: !this.listRowsLayout,
      isCurrent: this.isCurrentSong(song),
      highlighted: this.isHighlightedSong(song),
      selectable: this.selection.manageMode,
      isFavorite: this.isFavoriteForUi(song.id),
      showActions: this.listRowsLayout || !this.selection.manageMode,
      cloudState: this.vm.cloudLibrary.cloudSyncBadgeState(song),
      downloading: this.vm.cloudLibrary.isCloudSongDownloading(song.id),
      selected: this.selection.isSelected(song.id),
      onFavorite: () => {
        this.onFavoriteSong(song);
      },
      onMore: () => {
        this.onMoreSong(song);
      },
      onLongPress: () => {
        this.onLongPressSong(song);
      },
      onTap: () => {
        this.onTapSong(song);
      }
    })
  }

  @Builder
  GroupItem(mode: number, group: SongGroup) {
    if (this.listRowsLayout) {
      CollectionRow({
        title: group.title,
        subtitle: mode === LibraryView.ALBUMS ? group.subtitle : '',
        countText: I18n.plural('song_count_short', group.songs.length),
        coverPath: group.coverPath,
        coverVersion: this.coverVersionForUi(),
        onTap: () => {
          if (this.selection.manageMode) {
            return;
          }
          this.onTapGroup(group);
        }
      })
    } else {
      CollectionCard({
        title: group.title,
        subtitle: mode === LibraryView.ALBUMS ? group.subtitle : '',
        countText: I18n.plural('song_count_short', group.songs.length),
        coverPath: group.coverPath,
        coverVersion: this.coverVersionForUi(),
        coverSize: this.coverSize,
        onTap: () => {
          if (this.selection.manageMode) {
            return;
          }
          this.onTapGroup(group);
        }
      })
    }
  }

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      GridSurface({
        scroller: this.scroller,
        restoreIndex: this.restoreIndex,
        layoutVersion: this.mode === LibraryView.SONGS ? this.layoutVersion : 0,
        pullToRefresh: true,
        hintText: this.hintText,
        paddingTop: this.paddingTop,
        paddingRight: this.paddingRight,
        columnsTemplate: this.columnsTemplate,
        columnsGap: GRID_GAP,
        rowsGap: this.rowsGap,
        contentEndOffset: this.contentEndOffset,
        refreshing: this.refreshing,
        onRefresh: () => {
          this.onPullRefresh();
        },
        onScrollStart: () => {
          this.vm.covers.setCoverRestorePaused(true);
        },
        onScrollStop: () => {
          this.vm.covers.setCoverRestorePaused(false);
        },
        onScrollIndex: (first: number, last: number) => {
          if (this.mode === LibraryView.SONGS && this.layoutSwitching) {
            return;
          }
          this.onVisibleRange(first, last);
        }
      }) {
        if (this.mode === LibraryView.SONGS) {
          LazyForEach(this.songsSource, (song: Song) => {
            GridItem() {
              this.SongItem(song)
            }
          }, (song: Song) => `${song.id}-${this.languageVersion}`)
        } else {
          LazyForEach(this.groupSource, (group: SongGroup) => {
            GridItem() {
              this.GroupItem(this.mode, group)
            }
          }, (group: SongGroup) =>
            `${this.mode}-${this.getGroupKey(group)}-${this.languageVersion}`)
        }
      }

      if (!this.selection.manageMode && this.letters.length > 0) {
        AlphabetIndexBar({
          letters: this.letters,
          selectedLetter: this.selectedLetter,
          onSelect: (letter: string) => {
            this.onIndexSelect(letter);
          },
          onIndexTouch: (event: TouchEvent) => {
            this.onIndexTouch(event);
          }
        })
      }
    }
    .layoutWeight(1)
    .width('100%')
    .opacity(this.layoutSwitching && this.restoreIndex > 0 ? 0 : 1)
    .hitTestBehavior(this.layoutSwitching && this.restoreIndex > 0 ? HitTestMode.Block : HitTestMode.Default)
    .onAreaChange((oldValue: Area, newValue: Area) => {
      if (this.mode !== LibraryView.SONGS) {
        return;
      }
      const width: number = Number(newValue.width);
      if (width > 0 && Math.abs(width - this.gridWidth) > 0.5) {
        this.gridWidth = width;
        this.songsSource.reload();
      }
    })
  }
}
