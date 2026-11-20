import { I18n } from '../../common/I18n';
import { Theme } from '../../common/Theme';
import { Song } from '../../model/Song';
import { PlayerViewModel } from '../../viewmodel/PlayerViewModel';
import { SongGroup } from '../../pages/index/LibraryTypes';
import { ListSurface } from '../ListSurface';
import { SongRow } from '../SongRow';
import { EmptyStateView } from '../EmptyStateView';
import { AlphabetIndexBar } from './AlphabetIndexBar';
import {
  HEADER_CONTROL_SIZE, INDEX_BAR_RESERVED_WIDTH, PICKER_CONTENT_END_OFFSET, PICKER_SECTION_VERTICAL_MARGIN,
  SEARCH_CARET_WIDTH, SEARCH_CLEAR_ICON_SIZE, SEARCH_ICON_SIZE, SHEET_SECTION_GAP
} from '../../pages/index/LibraryConstants';

@Component
export struct PlaylistSongEditor {
  @ObjectLink vm: PlayerViewModel;
  @Link searchText: string;
  @Link refreshing: boolean;
  @Prop groups: SongGroup[] = [];
  @Prop letters: string[] = [];
  @Link activeLetter: string;
  @Prop summary: string = '';
  @Prop languageVersion: number = 0;
  @Prop existingIds: string[] = [];
  @Link selectedIds: string[];
  @Link removedIds: string[];
  scroller: Scroller = new Scroller();
  onToggleSong: (songId: string) => void = () => {};
  onSelectLetter: (letter: string) => void = () => {};
  onIndexTouch: (event: TouchEvent) => void = () => {};
  onClearSearch: () => void = () => {};
  /** 索引拖动期间忽略列表滚动回写，避免 activeLetter 反复更新。 */
  private indexTouching: boolean = false;

  /** 歌单内歌曲默认勾选，取消勾选即待移出；歌单外歌曲按本次勾选显示。 */
  private isChecked(id: string): boolean {
    if (this.existingIds.indexOf(id) >= 0) {
      return this.removedIds.indexOf(id) < 0;
    }
    return this.selectedIds.indexOf(id) >= 0;
  }

  @Builder
  GroupHeader(group: SongGroup) {
    Row() {
      Text(group.key)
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
          .onChange((value: string) => {
            this.searchText = value;
          })
      }
      .width('100%')
      .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
      .margin({ top: SHEET_SECTION_GAP })

      if (this.summary.length > 0) {
        Text(this.summary)
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.TEXT_3)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
          .margin({ top: PICKER_SECTION_VERTICAL_MARGIN, bottom: PICKER_SECTION_VERTICAL_MARGIN })
      }

      Stack({ alignContent: Alignment.TopEnd }) {
        ListSurface({
          scroller: this.scroller,
          pullToRefresh: false,
          contentEndOffset: PICKER_CONTENT_END_OFFSET,
          paddingRight: this.letters.length > 0 ? INDEX_BAR_RESERVED_WIDTH : Theme.PAGE_PADDING,
          refreshing: this.refreshing,
          onScrollIndex: (start: number) => {
            if (this.indexTouching) {
              return;
            }
            if (start >= 0 && start < this.groups.length) {
              const letter: string = this.groups[start].key;
              if (letter.length > 0 && letter !== this.activeLetter) {
                this.activeLetter = letter;
              }
            }
          }
        }) {
          if (this.groups.length === 0) {
            ListItem() {
              EmptyStateView({
                iconName: 'search',
                title: I18n.t('no_matching_songs'),
                actionLabel: I18n.t('clear_search'),
                compact: true,
                fill: false,
                topPadding: 48,
                onAction: () => {
                  this.onClearSearch();
                }
              })
            }
          } else {
            ForEach(this.groups, (group: SongGroup) => {
              ListItemGroup({ header: this.GroupHeader(group) }) {
                ForEach(group.songs, (song: Song) => {
                  ListItem() {
                    SongRow({
                      title: song.title,
                      artist: song.artist,
                      album: song.album,
                      coverPath: song.coverPath,
                      coverVersion: this.vm.coverVersion,
                      selectable: true,
                      selected: this.isChecked(song.id),
                      showActions: false,
                      onTap: () => {
                        this.onToggleSong(song.id);
                      }
                    })
                  }
                }, (song: Song) => `${song.id}-${this.languageVersion}`)
              }
            }, (group: SongGroup) => `${group.key}-${group.songs.length}-${this.languageVersion}`)
          }
        }

        if (this.letters.length > 0) {
          AlphabetIndexBar({
            letters: this.letters,
            selectedLetter: this.activeLetter,
            onSelect: (letter: string) => {
              this.onSelectLetter(letter);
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
