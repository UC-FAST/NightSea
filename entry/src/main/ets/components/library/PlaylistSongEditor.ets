import { I18n } from '../../common/I18n';
import { SEARCH_DEBOUNCE_MS } from '../../common/Timing';
import { Theme } from '../../common/Theme';
import { ArrayDataSource } from '../../common/ArrayDataSource';
import { Song, SongSortMode } from '../../model/Song';
import { PlayerViewModel } from '../../viewmodel/PlayerViewModel';
import { PlaylistPickerController } from '../../viewmodel/controllers/PlaylistPickerController';
import { filterSongs, groupSongs } from '../../common/library/LibraryData';
import { LibraryView } from '../../common/library/LibraryTypes';
import { ListSurface } from '../ListSurface';
import { SongRow } from '../SongRow';
import { EmptyStateView } from '../EmptyStateView';
import { AlphabetIndexBar } from './AlphabetIndexBar';
import {
  HEADER_CONTROL_SIZE, INDEX_BAR_RESERVED_WIDTH, PICKER_CONTENT_END_OFFSET,
  SEARCH_CARET_WIDTH, SEARCH_CLEAR_ICON_SIZE, SEARCH_ICON_SIZE
} from '../../common/library/LibraryConstants';
import { EMPTY_STATE_TOP_PADDING, SHEET_SECTION_GAP } from '../../common/LayoutConstants';

/** 扁平化选歌行：分组标题与歌曲共用同一个 LazyForEach 数据源。 */
class NightSeaPickerRow {
  header: boolean = false;
  key: string = '';
  song: Song = new Song();
}

@Component
export struct PlaylistSongEditor {
  @ObjectLink vm: PlayerViewModel;
  @ObjectLink @Watch('syncSelectionSets') picker: PlaylistPickerController;
  @Link refreshing: boolean;
  /** 曲库/屏蔽/排序/语言版本组合：变化时重建分组行。 */
  @Prop @Watch('onDataVersionChanged') dataVersion: string = '';

  @Prop languageVersion: number = 0;
  @Prop @Watch('syncSelectionSets') existingIds: string[] = [];


  onToggleSong: (songId: string) => void = () => {};
  onIndexTouch: (event: TouchEvent) => void = () => {};
  /** 选择/行内容版本：普通 Set/rows 变化后驱动 LazyForEach 行与空态重建。 */
  @State private uiVersion: number = 0;
  /** 封面版本：云端/联网封面落盘后驱动选歌行封面重建。 */
  @StorageProp('coverVersion') private coverVersionMirror: number = 0;
  /** 索引拖动期间忽略列表滚动回写，避免 activeLetter 反复更新。 */
  private indexTouching: boolean = false;
  private appliedQuery: string = '';
  private searchTimer: number = -1;
  private rowsKey: string = '';
  private rows: NightSeaPickerRow[] = [];
  private rowSource: ArrayDataSource<NightSeaPickerRow> = new ArrayDataSource<NightSeaPickerRow>();
  private letters: string[] = [];
  private groupRowIndex: Map<string, number> = new Map<string, number>();
  /** 每一行对应的当前分组字母：歌曲行继承最近的分组标题。 */
  private rowLetters: string[] = [];
  private existingSet: Set<string> = new Set<string>();
  private selectedSet: Set<string> = new Set<string>();
  private removedSet: Set<string> = new Set<string>();

  aboutToAppear(): void {
    this.syncSelectionSets();
    this.rebuildRows();
  }

  aboutToDisappear(): void {
    if (this.searchTimer >= 0) {
      clearTimeout(this.searchTimer);
      this.searchTimer = -1;
    }
  }

  onDataVersionChanged(): void {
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

  syncSelectionSets(): void {
    this.existingSet = new Set<string>(this.existingIds);
    this.selectedSet = new Set<string>(this.picker.pickerSelectedIds);
    this.removedSet = new Set<string>(this.picker.pickerRemovedIds);
    this.uiVersion++;
  }

  /** 歌单内歌曲默认勾选，取消勾选即待移出；歌单外歌曲按本次勾选显示。 */
  private isChecked(id: string): boolean {
    if (this.uiVersion < 0) {
      return false;
    }
    if (this.existingSet.has(id)) {
      return !this.removedSet.has(id);
    }
    return this.selectedSet.has(id);
  }

  private rowsEmptyForUi(): boolean {
    return this.uiVersion >= 0 && this.rows.length === 0;
  }

  /** 云同步关闭时，可选列表可能只剩被隐藏的 cloudOnly 歌曲。 */
  private cloudOnlyHiddenEmptyForUi(): boolean {
    if (this.uiVersion < 0 || this.appliedQuery.trim().length > 0 || !this.vm.isCloudSongsHidden()) {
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
    this.syncSelectionSets();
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
    const key: string = `${this.dataVersion}|${this.appliedQuery}|${this.vm.libraryVersion}|` +
      `${this.vm.blockedVersion}|${this.vm.sortMode}|${this.vm.sortAscending}|${this.languageVersion}|` +
      `${cloudHidden ? 1 : 0}`;
    if (key === this.rowsKey) {
      return;
    }
    this.rowsKey = key;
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
    this.uiVersion++;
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
    } catch (err) {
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
          .onChange((value: string) => {
            this.picker.pickerSearch = value;
            this.onSearchChanged();
          })
      }
      .width('100%')
      .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
      .margin({ top: SHEET_SECTION_GAP })

      Stack({ alignContent: Alignment.TopEnd }) {
        ListSurface({
          scroller: this.listScroller,
          pullToRefresh: false,
          contentEndOffset: PICKER_CONTENT_END_OFFSET,
          paddingRight: this.letters.length > 0 ? INDEX_BAR_RESERVED_WIDTH : Theme.PAGE_PADDING,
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
                    coverVersion: this.coverVersionMirror,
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

        if (this.letters.length > 0 && this.picker.pickerSearch.trim().length === 0) {
          AlphabetIndexBar({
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
