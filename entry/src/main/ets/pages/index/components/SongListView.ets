import { I18n } from '../../../common/I18n';
import { Song } from '../../../model/Song';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { ArrayDataSource } from '../../../common/ArrayDataSource';
import { SongEntryView } from './SongEntryView';
import { CollectionRow } from '../../../components/CollectionRow';
import { CollectionCard } from '../../../components/CollectionCard';
import { LibrarySelection } from '../../../viewmodel/LibrarySelection';
import { LibraryView, SongGroup } from '../../../common/library/LibraryTypes';
import { CloudSyncBadgeState } from '../../../model/CloudSyncBadgeState';
import { LibraryRootGrid } from './LibraryRootGrid';
import { AddEntryTile } from '../../../components/library/AddEntryTile';
import { LibraryGridLayout } from '../GridMetrics';
import { songSearchSubtitleOverride } from '../../../common/library/SongSearch';

@ComponentV2
export struct SongListView {
  @Require @Param vm: PlayerViewModel;
  @Require @Param selection: LibrarySelection;
  @Param mode: number = 0;
  @Param songsSource: ArrayDataSource<Song> = new ArrayDataSource<Song>();
  @Param groupSource: ArrayDataSource<SongGroup> = new ArrayDataSource<SongGroup>();
  /** 已归一化搜索词：传给行做命中高亮与文件名兜底副标题。 */
  @Param searchQuery: string = '';
  @Param scroller: ListScroller = new ListScroller();
  @Param restoreIndex: number = 0;
  @Param listRowsLayout: boolean = true;
  @Param layout: LibraryGridLayout = new LibraryGridLayout();
  @Param contentEndOffset: number = 0;
  @Param layoutVersion: number = 0;
  @Param layoutSwitching: boolean = false;
  @Param layoutEpoch: number = 0;
  @Param refreshing: boolean = false;
  @Param selectedLetter: string = '';
  @Param languageVersion: number = 0;
  /** 非空时在列表/网格末尾追加新增入口磁贴。 */
  @Param addTileLabel: string = '';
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
  @Event onLongPressGroup: (group: SongGroup) => void = () => {
  };
  @Event onToggleGroup: (group: SongGroup) => void = () => {
  };
  @Event onAddTile: () => void = () => {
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

  /** 歌曲 item key：搜索词非空时追加，保证查询变化但结果集不变也能刷新高亮。 */
  private songItemKey(song: Song): string {
    const base: string = `${song.id}-${this.languageVersion}-${this.layoutEpoch}`;
    return this.searchQuery.length > 0 ? `${base}-${this.searchQuery}` : base;
  }

  @Builder
  SongItem(song: Song) {
    SongEntryView({
      songId: song.id,
      title: song.title,
      artist: song.artist,
      album: song.album,
      subtitleOverride: songSearchSubtitleOverride(song, this.searchQuery),
      highlightQuery: this.searchQuery,
      coverPath: song.coverPath,
      coverVersion: this.coverVersionForUi(),
      coverSize: this.layout.coverSize,
      grid: !this.listRowsLayout,
      isCurrent: this.isCurrentSong(song),
      playing: this.vm.isPlaying,
      highlighted: this.isHighlightedSong(song),
      selectable: this.selection.manageMode,
      isFavorite: this.isFavoriteForUi(song.id),
      showActions: this.listRowsLayout || !this.selection.manageMode,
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
        subtitle: mode === LibraryView.ALBUMS || mode === LibraryView.NAS ? group.subtitle : '',
        countText: group.showCount ? I18n.plural('song_count_short', group.songs.length) : group.countText,
        coverPath: group.coverPath,
        coverVersion: this.coverVersionForUi(),
        iconName: group.iconName,
        loading: mode === LibraryView.NAS &&
          this.vm.nasTabController.connectingConnectionId === group.key,
        cloudState: mode === LibraryView.NAS
          ? this.vm.cloudLibrary.nasConnectionCloudBadgeState(group.key, this.vm.cloudBadge)
          : CloudSyncBadgeState.HIDDEN,
        nasDownloading: mode === LibraryView.NAS &&
          this.vm.nasTabController.isConnectionDownloading(group.key),
        selectable: mode === LibraryView.NAS && this.selection.manageMode,
        selected: mode === LibraryView.NAS && this.selection.isSelected(group.key),
        revealAnimation: false,
        longPressActionLabel: mode === LibraryView.NAS && !this.selection.manageMode
          ? I18n.t('manage') : '',
        onTap: () => {
          if (this.selection.manageMode) {
            this.onToggleGroup(group);
            return;
          }
          this.onTapGroup(group);
        },
        onLongPress: () => {
          this.onLongPressGroup(group);
        }
      })
    } else {
      CollectionCard({
        title: group.title,
        subtitle: mode === LibraryView.ALBUMS || mode === LibraryView.NAS ? group.subtitle : '',
        countText: group.showCount ? I18n.plural('song_count_short', group.songs.length) : group.countText,
        coverPath: group.coverPath,
        coverVersion: this.coverVersionForUi(),
        coverSize: this.layout.coverSize,
        iconName: group.iconName,
        loading: mode === LibraryView.NAS &&
          this.vm.nasTabController.connectingConnectionId === group.key,
        cloudState: mode === LibraryView.NAS
          ? this.vm.cloudLibrary.nasConnectionCloudBadgeState(group.key, this.vm.cloudBadge)
          : CloudSyncBadgeState.HIDDEN,
        nasDownloading: mode === LibraryView.NAS &&
          this.vm.nasTabController.isConnectionDownloading(group.key),
        selectable: mode === LibraryView.NAS && this.selection.manageMode,
        selected: mode === LibraryView.NAS && this.selection.isSelected(group.key),
        revealAnimation: false,
        longPressActionLabel: mode === LibraryView.NAS && !this.selection.manageMode
          ? I18n.t('manage') : '',
        onTap: () => {
          if (this.selection.manageMode) {
            this.onToggleGroup(group);
            return;
          }
          this.onTapGroup(group);
        },
        onLongPress: () => {
          this.onLongPressGroup(group);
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
      paddingRight: this.layout.paddingRight,
      indexListGap: this.layout.indexListGap,
      columnsTemplate: this.layout.columnsTemplate,
      contentEndOffset: this.contentEndOffset,
      letters: this.layout.letters,
      selectedLetter: this.selectedLetter,
      listRowsLayout: this.listRowsLayout,
      contentOpacity: this.layoutSwitching ? 0 : 1,
      blockTouches: this.layoutSwitching,
      refreshing: this.refreshing,
      showRefreshIndicator: true,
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
        }, (song: Song) => this.songItemKey(song))
      } else {
        LazyForEach(this.groupSource, (group: SongGroup) => {
          GridItem() {
            this.GroupItem(this.mode, group)
          }
        }, (group: SongGroup) =>
          `${this.mode}-${this.getGroupKey(group)}-${this.languageVersion}-${this.layoutEpoch}`)
      }
      if (this.addTileLabel.length > 0) {
        GridItem() {
          AddEntryTile({
            grid: !this.listRowsLayout,
            coverSize: this.layout.coverSize,
            label: this.addTileLabel,
            onTap: () => {
              this.onAddTile();
            }
          })
        }
      }
    }
  }
}
