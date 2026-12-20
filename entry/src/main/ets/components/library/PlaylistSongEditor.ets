import { SEARCH_DEBOUNCE_MS } from '../../common/SearchTiming';
import { Theme } from '../../common/Theme';
import { ArrayDataSource } from '../../common/ArrayDataSource';
import { sameArrayItems } from '../../common/ArrayUtils';
import { Debouncer } from '../../common/Debouncer';
import { Song, SongSortMode } from '../../model/Song';
import { PlayerViewModel } from '../../viewmodel/PlayerViewModel';
import { GripState, gripState } from '../../viewmodel/GripState';
import { PlaylistPickerController } from '../../viewmodel/controllers/PlaylistPickerController';
import {
  filterPickerSongs, groupSongs, isCloudOnlyHiddenEmpty
} from '../../common/library/LibraryData';
import { LibraryView } from '../../common/library/LibraryTypes';
import { ListSurface } from '../ListSurface';
import { SongRow } from '../SongRow';
import { SearchField } from '../SearchField';
import { SongPickerEmptyState } from './SongPickerEmptyState';
import { AlphabetIndexHost } from './AlphabetIndexHost';
import {
  INDEX_BAR_RESERVED_WIDTH, INDEX_SLIDE_MS, SONG_ROW_INDEX_GAP
} from '../../common/library/LibraryConstants';

/** 扁平化选歌行：分组标题与歌曲共用同一个 LazyForEach 数据源。 */
class PlaylistPickerRow {
  header: boolean = false;
  key: string = '';
  song: Song = new Song();
}

@ComponentV2
export struct PlaylistSongEditor {
  @Require @Param vm: PlayerViewModel;
  @Require @Param picker: PlaylistPickerController;
  @Param languageVersion: number = 0;
  /** 搜索框与列表内容的左右内边距；全宽弹层传 SHEET_SIDE_PADDING。 */
  @Param sidePadding: number = Theme.PAGE_PADDING;

  @Event onToggleSong: (songId: string) => void = () => {};
  @Event onIndexTouch: (event: TouchEvent) => void = () => {};
  /** 索引拖动期间忽略列表滚动回写，避免 activeLetter 反复更新。 */
  private indexTouching: boolean = false;
  private appliedQuery: string = '';
  private searchDebouncer: Debouncer = new Debouncer(SEARCH_DEBOUNCE_MS);
  @Local private rows: PlaylistPickerRow[] = [];
  private rowSource: ArrayDataSource<PlaylistPickerRow> = new ArrayDataSource<PlaylistPickerRow>();
  private rowKeys: string[] = [];
  @Local private letters: string[] = [];
  private groupRowIndex: Map<string, number> = new Map<string, number>();
  /** 每一行对应的当前分组字母：歌曲行继承最近的分组标题。 */
  private rowLetters: string[] = [];
  @Local private grip: GripState = gripState;
  @Local private indexDisplayOnLeft: boolean = gripState.isLeft();

  @Monitor('grip.holdingSide')
  onGripSideChanged(): void {
    if (!this.indexBarVisible()) {
      this.indexDisplayOnLeft = this.grip.isLeft();
    }
  }

  private indexBarVisible(): boolean {
    return this.letters.length > 0 && this.picker.pickerSearch.trim().length === 0;
  }

  private indexSidePadding(): number {
    return this.indexBarVisible() ? INDEX_BAR_RESERVED_WIDTH + SONG_ROW_INDEX_GAP : this.sidePadding;
  }

  aboutToAppear(): void {
    this.rebuildRows();
  }

  aboutToDisappear(): void {
    this.searchDebouncer.cancel();
  }

  /** 曲库/屏蔽/排序/云端可用性/语言变化：直接重建分组行，不再维护字符串缓存键。 */
  @Monitor('vm.libraryVersion', 'vm.blocklistIds', 'vm.sortMode', 'vm.sortAscending',
    'vm.cloudLibraryAvailable', 'languageVersion')
  onRowsInputChanged(mon?: IMonitor): void {
    this.rebuildRows();
  }

  /** 输入即时显示，150ms 后再重算分组，避免逐键全库过滤。 */
  onSearchChanged(): void {
    this.searchDebouncer.schedule(() => {
      const next: string = this.picker.pickerSearch.trim();
      if (next !== this.appliedQuery) {
        this.appliedQuery = next;
        this.rebuildRows();
      }
    });
  }

  /** 歌单内歌曲默认勾选，取消勾选即待移出；歌单外歌曲按本次勾选显示。 */
  private isChecked(id: string): boolean {
    return this.picker.isEffectiveChecked(id);
  }

  private rowsEmptyForUi(): boolean {
    return this.rows.length === 0;
  }

  private toggleRow(songId: string): void {
    this.onToggleSong(songId);
  }

  private clearSearch(): void {
    this.searchDebouncer.cancel();
    this.picker.pickerSearch = '';
    this.appliedQuery = '';
    this.rebuildRows();
  }

  private rebuildRows(): void {
    const cloudHidden: boolean = this.vm.isCloudSongsHidden();
    const filtered: Song[] = filterPickerSongs(
      this.vm.songs, this.appliedQuery, this.vm.blocklistIds, cloudHidden);
    const groups = groupSongs(filtered, LibraryView.SONGS, SongSortMode.TITLE, true);
    const rows: PlaylistPickerRow[] = [];
    const keys: string[] = [];
    const letters: string[] = [];
    const groupRowIndex: Map<string, number> = new Map<string, number>();
    const rowLetters: string[] = [];
    for (let i = 0; i < groups.length; i++) {
      const group = groups[i];
      const letter: string = group.key;
      if (letter.length === 0) {
        continue;
      }
      if (letters.indexOf(letter) < 0) {
        letters.push(letter);
      }
      const header: PlaylistPickerRow = new PlaylistPickerRow();
      header.header = true;
      header.key = letter;
      groupRowIndex.set(letter, rows.length);
      rows.push(header);
      keys.push(`h-${letter}-${this.languageVersion}`);
      rowLetters.push(letter);
      for (let j = 0; j < group.songs.length; j++) {
        const row: PlaylistPickerRow = new PlaylistPickerRow();
        row.header = false;
        row.key = letter;
        row.song = group.songs[j];
        rows.push(row);
        keys.push(`s-${letter}-${row.song.id}-${this.languageVersion}`);
        rowLetters.push(letter);
      }
    }
    this.rows = rows;
    this.letters = letters;
    this.groupRowIndex = groupRowIndex;
    this.rowLetters = rowLetters;
    if (!sameArrayItems(this.rowKeys, keys)) {
      this.rowKeys = keys;
      this.rowSource.setItems(rows);
    }
    if (this.letters.length === 0) {
      if (this.picker.pickerActiveLetter.length > 0) {
        this.picker.pickerActiveLetter = '';
      }
    } else if (this.picker.pickerActiveLetter.length === 0 || this.letters.indexOf(this.picker.pickerActiveLetter) < 0) {
      this.picker.pickerActiveLetter = this.letters[0];
    }
  }

  private jumpToLetter(letter: string): void {
    const target: number | undefined = this.groupRowIndex.get(letter);
    if (target === undefined) {
      return;
    }
    this.picker.pickerActiveLetter = letter;
    this.scrollToRow(target);
  }

  private scrollToRow(index: number): void {
    try {
      this.listScroller.scrollToIndex(index, false, ScrollAlign.START);
    } catch (err) { // silent-ok: 字母跳转时列表尚未布局可忽略
    }
  }

  private listScroller: Scroller = new Scroller();

  /** 水平内边距由 ListSurface 统一提供，避免与外层 padding 叠加。 */
  @Builder
  GroupHeader(letter: string) {
    Row() {
      Text(letter)
        .fontSize(Theme.F_GROUP_TITLE)
        .fontWeight(FontWeight.Bold)
        .fontColor(Theme.TEXT_3)
    }
    .width('100%')
    .height(Theme.GROUP_HEADER)
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Column() {
      Row() {
        SearchField({
          value: this.picker.pickerSearch,
          onValueChange: (value: string) => {
            this.picker.pickerSearch = value;
            this.onSearchChanged();
          }
        })
          .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: this.sidePadding, right: this.sidePadding })

      Stack({ alignContent: this.indexDisplayOnLeft ? Alignment.TopStart : Alignment.TopEnd }) {
        ListSurface({
          scroller: this.listScroller,
          paddingAnimationMs: INDEX_SLIDE_MS,
          paddingLeft: this.indexDisplayOnLeft ? this.indexSidePadding() : this.sidePadding,
          paddingRight: this.indexDisplayOnLeft ? this.sidePadding : this.indexSidePadding(),
          onScrollIndex: (start: number) => {
            if (this.indexTouching) {
              return;
            }
            if (start >= 0 && start < this.rowLetters.length) {
              const letter: string = this.rowLetters[start];
              if (letter.length > 0 && letter !== this.picker.pickerActiveLetter) {
                this.picker.pickerActiveLetter = letter;
              }
            }
          }
        }) {
          if (this.rowsEmptyForUi()) {
            ListItem() {
              SongPickerEmptyState({
                query: this.appliedQuery,
                cloudOnlyHidden: isCloudOnlyHiddenEmpty(
                  this.vm.songs, this.appliedQuery, this.vm.isCloudSongsHidden()),
                showNoSongs: false,
                onClearSearch: () => {
                  this.clearSearch();
                }
              })
            }
          } else {
            LazyForEach(this.rowSource, (row: PlaylistPickerRow) => {
              ListItem() {
                if (row.header) {
                  this.GroupHeader(row.key)
                } else {
                  SongRow({
                    title: row.song.title,
                    artist: row.song.artist,
                    album: row.song.album,
                    coverPath: row.song.coverPath,
                    coverVersion: this.vm.coverVersion,
                    selectable: true,
                    selected: this.isChecked(row.song.id),
                    showActions: false,
                    onTap: () => {
                      this.toggleRow(row.song.id);
                    }
                  })
                }
              }
            }, (row: PlaylistPickerRow) => `${row.header ? 'h' : 's'}-${row.key}-${row.song.id}-${this.languageVersion}`)
          }
        }

        if (this.indexBarVisible()) {
          AlphabetIndexHost({
            targetOnLeft: this.grip.isLeft(),
            contextKey: 'picker',
            letters: this.letters,
            selectedLetter: this.picker.pickerActiveLetter,
            onSelect: (letter: string) => {
              this.jumpToLetter(letter);
            },
            onIndexTouch: (event: TouchEvent) => {
              if (event.type === TouchType.Down) {
                this.indexTouching = true;
              } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                this.indexTouching = false;
              }
              this.onIndexTouch(event);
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
    .layoutWeight(1)
    .width('100%')
  }
}
