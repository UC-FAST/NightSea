import { I18n } from '../../common/I18n';
import { SEARCH_DEBOUNCE_MS } from '../../common/Timing';
import { Theme } from '../../common/Theme';
import { ArrayDataSource } from '../../common/ArrayDataSource';
import { Song, SongSortMode } from '../../model/Song';
import { PlayerViewModel } from '../../viewmodel/PlayerViewModel';
import { GripState, gripState } from '../../viewmodel/GripState';
import { PlaylistPickerController } from '../../viewmodel/controllers/PlaylistPickerController';
import { filterSongs, groupSongs } from '../../common/library/LibraryData';
import { LibraryView } from '../../common/library/LibraryTypes';
import { ListSurface } from '../ListSurface';
import { SongRow } from '../SongRow';
import { EmptyStateView } from '../EmptyStateView';
import { AlphabetIndexHost } from './AlphabetIndexHost';
import {
  HEADER_CONTROL_SIZE, INDEX_BAR_RESERVED_WIDTH, INDEX_SLIDE_MS, PICKER_CONTENT_END_OFFSET,
  SEARCH_CARET_WIDTH, SEARCH_CLEAR_ICON_SIZE, SEARCH_ICON_SIZE
} from '../../common/library/LibraryConstants';
import { EMPTY_STATE_TOP_PADDING, SHEET_SECTION_GAP } from '../../common/LayoutConstants';

/** 扁平化选歌行：分组标题与歌曲共用同一个 LazyForEach 数据源。 */
class NightSeaPickerRow {
  header: boolean = false;
  key: string = '';
  song: Song = new Song();
}

@ComponentV2
export struct PlaylistSongEditor {
  @Require @Param vm: PlayerViewModel;
  @Require @Param picker: PlaylistPickerController;
  @Param refreshing: boolean = false;
  @Param languageVersion: number = 0;

  @Event onToggleSong: (songId: string) => void = () => {};
  @Event onIndexTouch: (event: TouchEvent) => void = () => {};
  /** 索引拖动期间忽略列表滚动回写，避免 activeLetter 反复更新。 */
  private indexTouching: boolean = false;
  private appliedQuery: string = '';
  private searchTimer: number = -1;
  @Local private rows: NightSeaPickerRow[] = [];
  private rowSource: ArrayDataSource<NightSeaPickerRow> = new ArrayDataSource<NightSeaPickerRow>();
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

  aboutToAppear(): void {
    this.rebuildRows();
  }

  aboutToDisappear(): void {
    if (this.searchTimer >= 0) {
      clearTimeout(this.searchTimer);
      this.searchTimer = -1;
    }
  }

  /** 曲库/屏蔽/排序/云端可用性/语言变化：直接重建分组行，不再维护字符串缓存键。 */
  @Monitor('vm.libraryVersion', 'vm.blockedIds', 'vm.sortMode', 'vm.sortAscending',
    'vm.cloudSourceFilterAvailable', 'languageVersion')
  onRowsInputChanged(mon?: IMonitor): void {
    this.rebuildRows();
  }

  /** 输入即时显示，150ms 后再重算分组，避免逐键全库过滤。 */
  onSearchChanged(): void {
    if (this.searchTimer >= 0) {
      clearTimeout(this.searchTimer);
    }
    this.searchTimer = setTimeout(() => {
      this.searchTimer = -1;
      const next: string = this.picker.pickerSearch.trim();
      if (next !== this.appliedQuery) {
        this.appliedQuery = next;
        this.rebuildRows();
      }
    }, SEARCH_DEBOUNCE_MS);
  }

  /** 歌单内歌曲默认勾选，取消勾选即待移出；歌单外歌曲按本次勾选显示。 */
  private isChecked(id: string): boolean {
    return this.picker.isPickerChecked(id);
  }

  private rowsEmptyForUi(): boolean {
    return this.rows.length === 0;
  }

  /** 云同步关闭时，可选列表可能只剩被隐藏的 cloudOnly 歌曲。 */
  private cloudOnlyHiddenEmptyForUi(): boolean {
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

  private toggleRow(songId: string): void {
    this.onToggleSong(songId);
  }

  private clearSearch(): void {
    if (this.searchTimer >= 0) {
      clearTimeout(this.searchTimer);
      this.searchTimer = -1;
    }
    this.picker.pickerSearch = '';
    this.appliedQuery = '';
    this.rebuildRows();
  }

  private rebuildRows(): void {
    const cloudHidden: boolean = this.vm.isCloudSongsHidden();
    let filtered: Song[] = filterSongs(this.vm.songs, this.appliedQuery, this.vm.blockedIds);
    if (cloudHidden) {
      filtered = filtered.filter((song: Song): boolean => !song.cloudOnly);
    }
    const groups = groupSongs(filtered, LibraryView.SONGS, SongSortMode.TITLE, true);
    const rows: NightSeaPickerRow[] = [];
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
      const header: NightSeaPickerRow = new NightSeaPickerRow();
      header.header = true;
      header.key = letter;
      groupRowIndex.set(letter, rows.length);
      rows.push(header);
      rowLetters.push(letter);
      for (let j = 0; j < group.songs.length; j++) {
        const row: NightSeaPickerRow = new NightSeaPickerRow();
        row.header = false;
        row.key = letter;
        row.song = group.songs[j];
        rows.push(row);
        rowLetters.push(letter);
      }
    }
    this.rows = rows;
    this.letters = letters;
    this.groupRowIndex = groupRowIndex;
    this.rowLetters = rowLetters;
    this.rowSource.setItems(rows);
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
    .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Column() {
      Row() {
        Search({ value: this.picker.pickerSearch, placeholder: $r('app.string.search_placeholder') })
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
            this.picker.pickerSearch = value;
            this.onSearchChanged();
          })
      }
      .width('100%')
      .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
      .margin({ top: SHEET_SECTION_GAP })

      Stack({ alignContent: this.indexDisplayOnLeft ? Alignment.TopStart : Alignment.TopEnd }) {
        ListSurface({
          scroller: this.listScroller,
          pullToRefresh: false,
          contentEndOffset: PICKER_CONTENT_END_OFFSET,
          paddingAnimationMs: this.indexBarVisible() ? INDEX_SLIDE_MS : 0,
          paddingLeft: this.letters.length > 0 && this.indexDisplayOnLeft
            ? INDEX_BAR_RESERVED_WIDTH : Theme.PAGE_PADDING,
          paddingRight: this.letters.length > 0 && !this.indexDisplayOnLeft
            ? INDEX_BAR_RESERVED_WIDTH : Theme.PAGE_PADDING,
          refreshing: this.refreshing,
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
              if (this.cloudOnlyHiddenEmptyForUi()) {
                EmptyStateView({
                  iconName: 'cloud-off',
                  title: I18n.t('cloud_sync_turned_off'),
                  compact: true,
                  fill: false,
                  topPadding: EMPTY_STATE_TOP_PADDING
                })
              } else {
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
              }
            }
          } else {
            LazyForEach(this.rowSource, (row: NightSeaPickerRow) => {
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
            }, (row: NightSeaPickerRow) => `${row.header ? 'h' : 's'}-${row.key}-${row.song.id}-${this.languageVersion}`)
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
