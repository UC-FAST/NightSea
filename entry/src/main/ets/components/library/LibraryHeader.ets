import { I18n } from '../../common/I18n';
import { Theme } from '../../common/Theme';
import { PlayerViewModel } from '../../viewmodel/PlayerViewModel';
import { HeaderActionButton } from '../HeaderActionButton';
import { TapButton } from '../TapButton';
import { LibraryView } from '../../common/library/LibraryTypes';
import {
  HEADER_CONTROL_SIZE, HEADER_DONE_HORIZONTAL_GAP,   HEADER_DONE_TRAILING_GAP, HEADER_DONE_VERTICAL_PADDING,
  MANAGE_TITLE_SIZE, SEARCH_CANCEL_LEADING_PADDING, SEARCH_CANCEL_TRAILING_PADDING, SEARCH_CARET_WIDTH,
  SEARCH_CLEAR_ICON_SIZE, SEARCH_ICON_SIZE, SEARCH_ROW_GAP, SEARCH_TRANSLATE_OFFSET
} from '../../common/library/LibraryConstants';

@ComponentV2
export struct LibraryHeader {
  @Require @Param vm: PlayerViewModel;
  @Param searchText: string = '';
  @Param languageVersion: number = 0;
  @Param title: string = '';
  /** 外屏/短屏：收紧标题字号与页头占用。 */
  @Param compact: boolean = false;
  @Param showSearchBar: boolean = false;
  @Param showSongPicker: boolean = false;
  @Param manageMode: boolean = false;
  @Param viewMode: number = 0;
  @Param listRowsLayout: boolean = true;
  @Param allSelected: boolean = false;
  @Param detailView: boolean = false;
  @Param playlistDetail: boolean = false;
  @Param groupDetail: boolean = false;
  @Param canRenamePlaylist: boolean = false;
  @Event onCloseSongPicker: () => void = () => {};
  @Event onExitManage: () => void = () => {};
  @Event onConfirmSongPicker: () => void = () => {};
  @Event onToggleSelectAll: () => void = () => {};
  @Event onOpenSongPicker: () => void = () => {};
  @Event onOpenRenameSheet: () => void = () => {};
  @Event onToggleSearch: () => void = () => {};
  @Event onCloseSearch: () => void = () => {};
  @Event onOpenImport: () => void = () => {};
  @Event onToggleListLayout: () => void = () => {};
  @Event onOpenSettings: () => void = () => {};
  @Event onCloseDetailView: () => void = () => {};
  @Event onSearchChange: (value: string) => void = () => {};

  /** 普通导入或手动文件夹同步显示 loading；回前台/冷启动自动同步不占用导入入口。 */
  private importingState(): boolean {
    return this.vm.isImporting || (this.vm.folderSyncing && !this.vm.folderAutoSyncing);
  }

  build() {
    Column() {
      Row({ space: this.compact ? 8 : Theme.HEADER_GAP }) {
        if (this.showSearchBar) {
          Row({ space: SEARCH_ROW_GAP }) {
            Search({ value: this.searchText, placeholder: $r('app.string.search_placeholder') })
              .id('headerSearchInput')
              .layoutWeight(1)
              .height(HEADER_CONTROL_SIZE)
              .backgroundColor(Theme.isDark ? Theme.WHITE_06 : Theme.BG_ELEV)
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
                this.onSearchChange(value);
              })

            Text($r('app.string.cancel'))
              .fontSize(Theme.F_SECONDARY)
              .fontColor(Theme.TEXT_2)
              .textShadow({
                radius: Theme.TEXT_SHADOW_RADIUS,
                color: Theme.TEXT_SHADOW,
                offsetX: 0,
                offsetY: Theme.TEXT_SHADOW_OFFSET_Y
              })
              .padding({ left: SEARCH_CANCEL_LEADING_PADDING, right: SEARCH_CANCEL_TRAILING_PADDING })
              .accessibilityText($r('app.string.cancel'))
              .accessibilityRole(AccessibilityRoleType.BUTTON)
              .accessibilityLevel('yes')
              .onClick(() => {
                this.onCloseSearch();
              })
          }
          .layoutWeight(1)
          .height(HEADER_CONTROL_SIZE)
          .transition(TransitionEffect.OPACITY
            .combine(TransitionEffect.translate({ y: -SEARCH_TRANSLATE_OFFSET }))
            .animation({ duration: Theme.D_TRANSITION, curve: Theme.EASE }))
        } else {
          if (this.showSongPicker) {
            TapButton({
              iconName: 'close',
              hitSize: Theme.HIT_SIZE,
              visualSize: Theme.CONTROL_VISUAL_SIZE,
              bg: Theme.WHITE_08,
              iconSize: Theme.ACTION_ICON,
              color: Theme.TEXT_1,
              accessibilityLabel: I18n.t('exit_edit'),
              onTap: () => {
                this.onCloseSongPicker();
              }
            })
          } else if (this.detailView && !this.manageMode) {
            HeaderActionButton({
              iconName: 'back',
              onTap: () => {
                this.onCloseDetailView();
              }
            })
          }

          if (this.manageMode) {
            TapButton({
              iconName: 'close',
              hitSize: Theme.HIT_SIZE,
              visualSize: Theme.CONTROL_VISUAL_SIZE,
              bg: Theme.WHITE_08,
              iconSize: Theme.ACTION_ICON,
              color: Theme.TEXT_1,
              accessibilityLabel: I18n.t('exit_manage'),
              onTap: () => {
                this.onExitManage();
              }
            })
          }

          Text(this.title)
            .fontSize(this.compact ? Theme.F_PAGE_TITLE_COMPACT : (this.manageMode ? MANAGE_TITLE_SIZE : Theme.F_PAGE_TITLE))
            .fontWeight(FontWeight.Bold)
            .fontColor(Theme.TEXT_1)
            .textShadow({
              radius: Theme.TEXT_SHADOW_RADIUS,
              color: Theme.TEXT_SHADOW,
              offsetX: 0,
              offsetY: Theme.TEXT_SHADOW_OFFSET_Y
            })
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          if (this.showSongPicker) {
            Text($r('app.string.done'))
              .fontSize(Theme.F_SECONDARY)
              .fontWeight(FontWeight.Medium)
              .fontColor(Theme.ACCENT)
              .textShadow({
                radius: Theme.TEXT_SHADOW_RADIUS,
                color: Theme.TEXT_SHADOW,
                offsetX: 0,
                offsetY: Theme.TEXT_SHADOW_OFFSET_Y
              })
              .padding({
                left: HEADER_DONE_HORIZONTAL_GAP,
                right: HEADER_DONE_TRAILING_GAP,
                top: HEADER_DONE_VERTICAL_PADDING,
                bottom: HEADER_DONE_VERTICAL_PADDING
              })
              .accessibilityText($r('app.string.done'))
              .accessibilityRole(AccessibilityRoleType.BUTTON)
              .accessibilityLevel('yes')
              .onClick(() => {
                this.onConfirmSongPicker();
              })
          } else if (this.manageMode) {
            TapButton({
              iconName: 'select-all',
              hitSize: Theme.HIT_SIZE,
              visualSize: Theme.CONTROL_VISUAL_SIZE,
              bg: Theme.WHITE_08,
              iconSize: 22,
              color: this.allSelected ? Theme.ACCENT : Theme.TEXT_2,
              accessibilityLabel: this.allSelected ? I18n.t('deselect_all') : I18n.t('select_all'),
              onTap: () => {
                this.onToggleSelectAll();
              }
            })
          } else {
            if (this.playlistDetail) {
              HeaderActionButton({
                iconName: 'search',
                onTap: () => {
                  this.onToggleSearch();
                }
              })
              HeaderActionButton({
                iconName: 'plus',
                onTap: () => {
                  this.onOpenSongPicker();
                }
              })
            } else if (this.groupDetail) {
              // 歌手/专辑/文件夹二级页只保留返回、标题与右侧操作入口
            } else if (this.viewMode === LibraryView.PLAYLISTS) {
              HeaderActionButton({
                iconName: 'search',
                onTap: () => {
                  this.onToggleSearch();
                }
              })

              if (this.importingState()) {
                Stack() {
                  LoadingProgress()
                    .width(HEADER_CONTROL_SIZE)
                    .height(HEADER_CONTROL_SIZE)
                    .color(Theme.ACCENT)
                }
                .width(HEADER_CONTROL_SIZE)
                .height(HEADER_CONTROL_SIZE)
                .accessibilityText(I18n.t('import_in_progress'))
                .accessibilityGroup(true)
                .accessibilityLevel('yes')
              } else {
                HeaderActionButton({
                  iconName: 'plus',
                  onTap: () => {
                    this.onOpenImport();
                  }
                })
              }
            } else {
              HeaderActionButton({
                iconName: 'search',
                onTap: () => {
                  this.onToggleSearch();
                }
              })

              if (this.importingState()) {
                Stack() {
                  LoadingProgress()
                    .width(HEADER_CONTROL_SIZE)
                    .height(HEADER_CONTROL_SIZE)
                    .color(Theme.ACCENT)
                }
                .width(HEADER_CONTROL_SIZE)
                .height(HEADER_CONTROL_SIZE)
                .accessibilityText(I18n.t('import_in_progress'))
                .accessibilityGroup(true)
                .accessibilityLevel('yes')
              } else {
                HeaderActionButton({
                  iconName: 'plus',
                  onTap: () => {
                    this.onOpenImport();
                  }
                })
              }
            }

            HeaderActionButton({
              iconName: this.listRowsLayout ? 'grid' : 'list',
              onTap: () => {
                this.onToggleListLayout();
              }
            })

            if (this.detailView) {
              if (this.playlistDetail && this.canRenamePlaylist) {
                HeaderActionButton({
                  iconName: 'edit',
                  onTap: () => {
                    this.onOpenRenameSheet();
                  }
                })
              }
            } else {
              HeaderActionButton({
                iconName: 'settings',
                onTap: () => {
                  this.onOpenSettings();
                }
              })
            }
          }
        }
      }
      .width('100%')
      .height(HEADER_CONTROL_SIZE)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
  }
}
