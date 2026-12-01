import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { Song } from '../../../model/Song';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { ArrayDataSource } from '../../../common/ArrayDataSource';
import { SongEntryView } from './SongEntryView';
import { CollectionRow } from '../../../components/CollectionRow';
import { CollectionCard } from '../../../components/CollectionCard';
import { LibrarySelection } from '../../../viewmodel/LibrarySelection';
import { LibraryView, SongGroup } from '../../../common/library/LibraryTypes';
import { LibraryRootGrid } from './LibraryRootGrid';
import { SONG_ROW_INDEX_GAP } from '../../../common/library/LibraryConstants';

@ComponentV2
export struct SongListView {
  @Require @Param vm: PlayerViewModel;
  @Require @Param selection: LibrarySelection;
  @Param mode: number = 0;
  @Param songsSource: ArrayDataSource<Song> = new ArrayDataSource<Song>();
  @Param groupSource: ArrayDataSource<SongGroup> = new ArrayDataSource<SongGroup>();
  @Param scroller: ListScroller = new ListScroller();
  @Param restoreIndex: number = 0;
  @Param listRowsLayout: boolean = true;
  @Param topInset: number = 0;
  @Param paddingRight: number = Theme.PAGE_PADDING;
  @Param columnsTemplate: string = '1fr';
  @Param contentEndOffset: number = 0;
  @Param layoutVersion: number = 0;
  @Param layoutSwitching: boolean = false;
  @Param layoutEpoch: number = 0;
  @Param refreshing: boolean = false;
  @Param letters: string[] = [];
  @Param selectedLetter: string = '';
  @Param coverSize: number = 160;
  @Param languageVersion: number = 0;
  /** 收藏歌单版本：收藏切换后驱动行/网格卡片的心形重建。 */
  /** 封面版本：云端/联网封面落盘后驱动行/网格卡片重建。 */
  @Event isCurrentSong: (song: Song) => boolean = (song: Song): boolean => false;
  @Event isHighlightedSong: (song: Song) => boolean = (song: Song): boolean => false;
  @Event getGroupKey: (group: SongGroup) => string = (group: SongGroup): string => group.key;
  @Event onPullRefresh: () => void = () => {
  };
  @Event onVisibleRange: (first: number, last: number) => void = () => {
  };
  @Event onTapSong: (song: Song) => void = () => {
  };
  @Event onLongPressSong: (song: Song) => void = () => {
  };
  @Event onFavoriteSong: (song: Song) => void = () => {
  };
  @Event onMoreSong: (song: Song) => void = () => {
  };
  @Event onTapGroup: (group: SongGroup) => void = () => {
  };
  @Event onIndexSelect: (letter: string) => void = () => {
  };
  @Event onIndexTouch: (event: TouchEvent) => void = () => {
  };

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
      showActions: this.listRowsLayout || !this.selection.manageMode,
      moreAlignRight: this.listRowsLayout,
      cloudState: this.vm.cloudLibrary.cloudSyncBadgeState(song, this.vm.cloudBadge),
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
        revealAnimation: false,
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
        revealAnimation: false,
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
    LibraryRootGrid({
      vm: this.vm,
      scroller: this.scroller,
      contextKey: 'song-' + this.mode,
      restoreIndex: this.restoreIndex,
      layoutVersion: this.mode === LibraryView.SONGS ? this.layoutVersion : 0,
      topInset: this.topInset,
      paddingRight: this.paddingRight,
      indexListGap: this.mode === LibraryView.SONGS || !this.listRowsLayout
        ? SONG_ROW_INDEX_GAP : 0,
      columnsTemplate: this.columnsTemplate,
      contentEndOffset: this.contentEndOffset,
      letters: this.letters,
      selectedLetter: this.selectedLetter,
      manageMode: this.selection.manageMode,
      listRowsLayout: this.listRowsLayout,
      contentOpacity: this.layoutSwitching ? 0 : 1,
      blockTouches: this.layoutSwitching,
      refreshing: this.refreshing,
      onRefresh: () => {
        this.onPullRefresh();
      },
      onScrollIndex: (first: number, last: number) => {
        if (this.mode === LibraryView.SONGS && this.layoutSwitching) {
          return;
        }
        this.onVisibleRange(first, last);
      },
      onIndexSelect: (letter: string) => {
        this.onIndexSelect(letter);
      },
      onIndexTouch: (event: TouchEvent) => {
        this.onIndexTouch(event);
      }
    }) {
      if (this.mode === LibraryView.SONGS) {
        LazyForEach(this.songsSource, (song: Song) => {
          GridItem() {
            this.SongItem(song)
          }
        }, (song: Song) => `${song.id}-${this.languageVersion}-${this.layoutEpoch}`)
      } else {
        LazyForEach(this.groupSource, (group: SongGroup) => {
          GridItem() {
            this.GroupItem(this.mode, group)
          }
        }, (group: SongGroup) =>
          `${this.mode}-${this.getGroupKey(group)}-${this.languageVersion}-${this.layoutEpoch}`)
      }
    }
  }
}
