import { SEARCH_DEBOUNCE_MS } from '../../../common/Timing';
import { ArrayDataSource } from '../../../common/ArrayDataSource';
import { Debouncer } from '../../../common/Debouncer';
import { Song } from '../../../model/Song';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { filterPickerSongs, isCloudOnlyHiddenEmpty } from '../../../common/library/LibraryData';
import { SheetHeader } from '../../../components/SheetHeader';
import { SongRow } from '../../../components/SongRow';
import { SearchField } from '../../../components/SearchField';
import { SongPickerEmptyState } from '../../../components/library/SongPickerEmptyState';
import {
  SHEET_BOTTOM_PADDING, SHEET_SECTION_GAP, SHEET_SIDE_PADDING, SHEET_TOP_PADDING
} from '../../../common/LayoutConstants';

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
  private searchDebouncer: Debouncer = new Debouncer(SEARCH_DEBOUNCE_MS);

  aboutToAppear(): void {
    this.rebuildSongs();
  }

  aboutToDisappear(): void {
    this.searchDebouncer.cancel();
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
    const songs: Song[] = filterPickerSongs(
      this.vm.songs, this.appliedQuery, this.vm.blockedIds, this.vm.isCloudSongsHidden());
    this.resultCount = songs.length;
    this.source.setItemsIfChanged(songs);
  }

  private onSearchChanged(): void {
    this.searchDebouncer.schedule(() => {
      const next: string = this.searchText.trim();
      if (next === this.appliedQuery) {
        return;
      }
      this.appliedQuery = next;
      this.rebuildSongs();
    });
  }

  private clearSearch(): void {
    this.searchDebouncer.cancel();
    this.searchText = '';
    this.appliedQuery = '';
    this.rebuildSongs();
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
        SearchField({
          value: this.searchText,
          onValueChange: (value: string) => {
            this.searchText = value;
            this.onSearchChanged();
          }
        })
          .layoutWeight(1)
      }
      .width('100%')
      .margin({ top: SHEET_SECTION_GAP })

      if (this.resultCount === 0) {
        SongPickerEmptyState({
          query: this.appliedQuery,
          cloudOnlyHidden: isCloudOnlyHiddenEmpty(
            this.vm.songs, this.appliedQuery, this.vm.isCloudSongsHidden()),
          showNoSongs: true,
          onClearSearch: () => {
            this.clearSearch();
          }
        })
          .layoutWeight(1)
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
