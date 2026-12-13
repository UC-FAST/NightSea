import { I18n } from '../../common/I18n';
import { Theme } from '../../common/Theme';
import { PlayerViewModel } from '../../viewmodel/PlayerViewModel';
import { HeaderActionButton } from '../HeaderActionButton';
import { SearchField } from '../SearchField';
import {
  DISABLED_ACTION_OPACITY, HEADER_CONTROL_SIZE, SEARCH_CANCEL_LEADING_PADDING,
  SEARCH_CANCEL_TRAILING_PADDING, SEARCH_ROW_GAP, SEARCH_TRANSLATE_OFFSET
} from '../../common/library/LibraryConstants';

const SEARCH_TOGGLE_DELAY_MS: number = 90;

@ComponentV2
export struct LibraryHeader {
  @Require @Param vm: PlayerViewModel;
  @Param searchText: string = '';
  @Param title: string = '';
  /** 外屏/短屏：收紧标题字号与页头占用。 */
  @Param compact: boolean = false;
  @Param showSearchBar: boolean = false;
  @Param manageMode: boolean = false;
  /** 空库根页：禁用搜索与布局切换。 */
  @Param rootActionsDisabled: boolean = false;
  @Param listRowsLayout: boolean = true;
  @Param detailView: boolean = false;
  @Param showDetailBack: boolean = true;
  @Param showSettingsInDetail: boolean = false;
  @Param playlistDetail: boolean = false;
  @Param groupDetail: boolean = false;
  @Param canRenamePlaylist: boolean = false;
  @Event onExitManage: () => void = () => {};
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

  private searchToggleTimer: number = -1;

  aboutToDisappear(): void {
    if (this.searchToggleTimer >= 0) {
      clearTimeout(this.searchToggleTimer);
      this.searchToggleTimer = -1;
    }
  }

  private scheduleSearchToggle(): void {
    if (this.searchToggleTimer >= 0) {
      clearTimeout(this.searchToggleTimer);
    }
    this.searchToggleTimer = setTimeout(() => {
      this.searchToggleTimer = -1;
      this.onToggleSearch();
    }, SEARCH_TOGGLE_DELAY_MS);
  }

  /** 普通导入或手动文件夹同步显示 loading；回前台/冷启动自动同步不占用导入入口。 */
  private importingState(): boolean {
    return this.vm.isImporting || (this.vm.folderSyncing && !this.vm.folderAutoSyncing);
  }

  build() {
    Column() {
      Row({ space: this.compact ? 8 : Theme.HEADER_GAP }) {
        if (this.showSearchBar && !this.manageMode) {
          Row({ space: SEARCH_ROW_GAP }) {
            SearchField({
              value: this.searchText,
              inputId: 'headerSearchInput',
              surfaceColor: Theme.isDark ? Theme.WHITE_06 : Theme.BG_ELEV,
              onValueChange: (value: string) => {
                this.onSearchChange(value);
              }
            })
              .layoutWeight(1)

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
          .alignItems(VerticalAlign.Center)
          .transition(TransitionEffect.OPACITY
            .combine(TransitionEffect.translate({ y: -SEARCH_TRANSLATE_OFFSET }))
            .animation({ duration: Theme.D_TRANSITION, curve: Theme.EASE }))
        } else {
          if (this.manageMode) {
            HeaderActionButton({
              iconName: 'back',
              disabled: false,
              onTap: () => {
                this.onExitManage();
              }
            })
          } else if (this.detailView && this.showDetailBack) {
            HeaderActionButton({
              iconName: 'back',
              disabled: false,
              onTap: () => {
                this.onCloseDetailView();
              }
            })
          }

          Text(this.title)
            .fontSize(this.compact ? Theme.F_PAGE_TITLE_COMPACT : Theme.F_PAGE_TITLE)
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

          if (this.playlistDetail) {
              HeaderActionButton({
                iconName: 'search',
                disabled: false,
                onTap: () => {
                  this.scheduleSearchToggle();
                }
              })
              HeaderActionButton({
                iconName: 'plus',
                disabled: this.manageMode,
                onTap: () => {
                  this.onOpenSongPicker();
                }
              })
            } else if (this.groupDetail) {
              // 歌手/专辑/文件夹二级页：搜索 + 布局切换
              HeaderActionButton({
                iconName: 'search',
                disabled: false,
                onTap: () => {
                  this.scheduleSearchToggle();
                }
              })
            } else {
              HeaderActionButton({
                iconName: 'search',
                disabled: this.rootActionsDisabled,
                onTap: () => {
                  this.scheduleSearchToggle();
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
                .opacity(this.manageMode ? DISABLED_ACTION_OPACITY : 1)
                .accessibilityText(I18n.t('import_in_progress'))
                .accessibilityGroup(true)
                .accessibilityLevel('yes')
              } else {
                HeaderActionButton({
                  iconName: 'plus',
                  disabled: this.manageMode,
                  onTap: () => {
                    this.onOpenImport();
                  }
                })
              }
            }

            HeaderActionButton({
              iconName: this.listRowsLayout ? 'grid' : 'list',
              disabled: this.manageMode || this.rootActionsDisabled,
              onTap: () => {
                this.onToggleListLayout();
              }
            })

            if (this.detailView) {
              if (this.playlistDetail && this.canRenamePlaylist) {
                HeaderActionButton({
                  iconName: 'edit',
                  disabled: this.manageMode,
                  onTap: () => {
                    this.onOpenRenameSheet();
                  }
                })
              }
              if (this.showSettingsInDetail) {
                HeaderActionButton({
                  iconName: 'settings',
                  disabled: this.manageMode,
                  onTap: () => {
                    this.onOpenSettings();
                  }
                })
              }
            } else {
              HeaderActionButton({
                iconName: 'settings',
                disabled: this.manageMode,
                onTap: () => {
                  this.onOpenSettings();
                }
              })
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
