import { I18n } from '../../../common/I18n';
import { SEARCH_DEBOUNCE_MS } from '../../../common/Timing';
import { Theme } from '../../../common/Theme';
import { ArrayDataSource } from '../../../common/ArrayDataSource';
import { Song } from '../../../model/Song';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { filterSongs } from '../../../common/library/LibraryData';
import { SheetHeader } from '../../../components/SheetHeader';
import { SongRow } from '../../../components/SongRow';
import { EmptyStateView } from '../../../components/EmptyStateView';
import {
  EMPTY_STATE_TOP_PADDING, SHEET_BOTTOM_PADDING, SHEET_SECTION_GAP, SHEET_SIDE_PADDING, SHEET_TOP_PADDING
} from '../../../common/LayoutConstants';
import {
  HEADER_CONTROL_SIZE, SEARCH_CARET_WIDTH, SEARCH_CLEAR_ICON_SIZE, SEARCH_ICON_SIZE
} from '../../../common/library/LibraryConstants';

/** 外部打开 .lrc 后：搜索并选择要应用该歌词的目标歌曲。 */
@ComponentV2
export struct LyricsApplySheet {
  @Require @Param vm: PlayerViewModel;
  @Param fileUri: string = '';
  @Param fileName: string = '';
  @Param currentSongId: string = '';
  @Param coverVersion: number = 0;
  @Param languageVersion: number = 0;
  @Param keyboardHeight: number = 0;
  @Event onApplied: () => void = () => {};
  @Event onClose: () => void = () => {};

  @Local private searchText: string = '';
  @Local private appliedQuery: string = '';
  @Local private resultCount: number = 0;
  private source: ArrayDataSource<Song> = new ArrayDataSource<Song>();
  private searchTimer: number = -1;

  aboutToAppear(): void {
    this.rebuildSongs();
  }

  aboutToDisappear(): void {
    if (this.searchTimer >= 0) {
      clearTimeout(this.searchTimer);
      this.searchTimer = -1;
    }
  }

  @Monitor('vm.libraryVersion', 'vm.blockedIds', 'languageVersion')
  onSongsChanged(): void {
    this.rebuildSongs();
  }

  @Monitor('fileUri')
  onFileChanged(): void {
    this.clearSearch();
  }

  private rebuildSongs(): void {
    let songs: Song[] = filterSongs(this.vm.songs, this.appliedQuery, this.vm.blockedIds);
    if (this.vm.isCloudSongsHidden()) {
      songs = songs.filter((song: Song): boolean => !song.cloudOnly);
    }
    this.resultCount = songs.length;
    this.source.setItemsIfChanged(songs);
  }

  private onSearchChanged(): void {
    if (this.searchTimer >= 0) {
      clearTimeout(this.searchTimer);
    }
    this.searchTimer = setTimeout(() => {
      this.searchTimer = -1;
      const next: string = this.searchText.trim();
      if (next === this.appliedQuery) {
        return;
      }
      this.appliedQuery = next;
      this.rebuildSongs();
    }, SEARCH_DEBOUNCE_MS);
  }

  private clearSearch(): void {
    if (this.searchTimer >= 0) {
      clearTimeout(this.searchTimer);
      this.searchTimer = -1;
    }
    this.searchText = '';
    this.appliedQuery = '';
    this.rebuildSongs();
  }

  /** 云同步关闭时，可选列表可能只剩被隐藏的 cloudOnly 歌曲。 */
  private cloudOnlyHiddenEmpty(): boolean {
    if (this.appliedQuery.trim().length > 0 || !this.vm.isCloudSongsHidden()) {
      return false;
    }
    const songs: Song[] = this.vm.songs;
    for (let i = 0; i < songs.length; i++) {
      if (songs[i].cloudOnly) {
        return true;
      }
    }
    return false;
  }

  private applyToSong(song: Song): void {
    if (this.vm.lyrics.applyLyricsFromUri(song.id, this.fileUri)) {
      this.onApplied();
    }
  }

  build() {
    Column() {
      SheetHeader({
        title: $r('app.string.apply_lyrics_title'),
        subtitle: this.fileName,
        onClose: () => {
          this.onClose();
        }
      })

      Row() {
        Search({ value: this.searchText, placeholder: $r('app.string.search_placeholder') })
          .layoutWeight(1)
          .height(HEADER_CONTROL_SIZE)
          .backgroundColor(Theme.WHITE_06)
          .borderRadius(Theme.R_FULL)
          .border({ width: 1, color: Theme.STROKE })
          .fontColor(Theme.TEXT_1)
          .textFont({ size: Theme.F_SECONDARY })
          .placeholderColor(Theme.TEXT_3)
          .placeholderFont({ size: Theme.F_SECONDARY })
          .caretStyle({ width: SEARCH_CARET_WIDTH, color: Theme.ACCENT })
          .enterKeyType(EnterKeyType.Search)
          .searchIcon({ size: SEARCH_ICON_SIZE, color: Theme.TEXT_3 })
          .cancelButton({
            style: CancelButtonStyle.INPUT,
            icon: { size: SEARCH_CLEAR_ICON_SIZE, color: Theme.TEXT_2 }
          })
          .accessibilityText(I18n.t('search_a11y'))
          .accessibilityLevel('yes')
          .onChange((value: string) => {
            this.searchText = value;
            this.onSearchChanged();
          })
      }
      .width('100%')
      .margin({ top: SHEET_SECTION_GAP })

      if (this.resultCount === 0) {
        if (this.appliedQuery.trim().length > 0) {
          EmptyStateView({
            iconName: 'search',
            title: I18n.t('no_matching_songs'),
            actionLabel: I18n.t('clear_search'),
            compact: true,
            fill: false,
            topPadding: EMPTY_STATE_TOP_PADDING,
            onAction: () => {
              this.clearSearch();
            }
          })
            .layoutWeight(1)
        } else if (this.cloudOnlyHiddenEmpty()) {
          EmptyStateView({
            iconName: 'cloud-off',
            title: I18n.t('cloud_sync_turned_off'),
            compact: true,
            fill: false,
            topPadding: EMPTY_STATE_TOP_PADDING
          })
            .layoutWeight(1)
        } else {
          EmptyStateView({
            iconName: 'music',
            title: I18n.t('no_songs_title'),
            compact: true,
            fill: false,
            topPadding: EMPTY_STATE_TOP_PADDING
          })
            .layoutWeight(1)
        }
      } else {
        List() {
          LazyForEach(this.source, (song: Song) => {
            ListItem() {
              SongRow({
                title: song.title,
                artist: song.artist,
                album: song.album,
                coverPath: song.coverPath,
                coverVersion: this.coverVersion,
                isCurrent: song.id === this.currentSongId,
                playing: song.id === this.currentSongId && this.vm.isPlaying,
                showActions: false,
                onTap: () => {
                  this.applyToSong(song);
                }
              })
            }
          }, (song: Song) => `${song.id}-${this.coverVersion}-${this.languageVersion}`)
        }
        .width('100%')
        .layoutWeight(1)
        .margin({ top: SHEET_SECTION_GAP })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%')
    .height('100%')
    .padding({
      left: SHEET_SIDE_PADDING,
      right: SHEET_SIDE_PADDING,
      top: SHEET_TOP_PADDING,
      bottom: SHEET_BOTTOM_PADDING + this.keyboardHeight
    })
  }
}
