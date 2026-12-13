import { Theme } from '../../../common/Theme';
import { LibraryViewState } from '../../../viewmodel/LibraryViewState';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { LibrarySelection } from '../../../viewmodel/LibrarySelection';
import { PlaylistPickerController } from '../../../viewmodel/controllers/PlaylistPickerController';
import { LibraryHeaderView } from './LibraryHeaderView';

/** 悬浮页头的派生值与回调；由 Index 实现，组件只负责布局。 */
export interface LibraryFloatingHeaderHost {
  pageTitle: () => string;
  hideHeader: () => boolean;
  detailView: () => boolean;
  showDetailBack: () => boolean;
  showSettingsInDetail: () => boolean;
  playlistDetail: () => boolean;
  groupDetail: () => boolean;
  canRenamePlaylist: () => boolean;
  headerHeight: () => number;
  onToggleSearch: () => void;
  onCloseSearch: () => void;
  onOpenImport: () => void;
  onToggleListLayout: () => void;
  onOpenSettings: () => void;
  onCloseDetailView: () => void;
  onExitManage: () => void;
  onSearchChange: (value: string) => void;
  onSelectTab: (mode: number) => void;
  onReorderTabs: (order: number[]) => void;
  onToggleSelectAll: () => void;
}

/** 悬浮页头：毛玻璃从屏幕顶端向下渐隐，列表内容从其下方穿过。 */
@ComponentV2
export struct LibraryFloatingHeaderView {
  @Require @Param vm: PlayerViewModel;
  @Require @Param selection: LibrarySelection;
  @Require @Param picker: PlaylistPickerController;
  @Require @Param state: LibraryViewState;
  @Require @Param host: LibraryFloatingHeaderHost;
  @Param safeTop: number = 44;
  @Param compactScreen: boolean = false;
  @Param languageVersion: number = 0;
  @Param rootActionsDisabled: boolean = false;
  @Param tabScroller: ListScroller = new ListScroller();

  build() {
    Stack({ alignContent: Alignment.Top }) {
      Stack() {
        Column()
          .width('100%')
          .height(this.host.headerHeight())
          .linearGradient({
            angle: 180,
            colors: [
              [Theme.BG_TOP_STRONG, 0.0],
              [Theme.BG_TOP_SOFT, 0.55],
              [Theme.TRANSPARENT, 1.0]
            ]
          })
          .hitTestBehavior(HitTestMode.None)
      }
      .width('100%')
      .height(this.host.headerHeight())
      .hitTestBehavior(HitTestMode.None)

      Column() {
        Column() {
          LibraryHeaderView({
            vm: this.vm,
            selection: this.selection,
            picker: this.picker,
            searchText: this.state.searchText,
            languageVersion: this.languageVersion,
            title: this.host.pageTitle(),
            compact: this.compactScreen,
            hideHeader: this.host.hideHeader(),
            showSearchBar: this.state.showSearchBar,
            viewMode: this.state.viewMode,
            listRowsLayout: this.state.listRowsLayout,
            detailView: this.host.detailView(),
            showDetailBack: this.host.showDetailBack(),
            showSettingsInDetail: this.host.showSettingsInDetail(),
            playlistDetail: this.host.playlistDetail(),
            groupDetail: this.host.groupDetail(),
            canRenamePlaylist: this.host.canRenamePlaylist(),
            rootActionsDisabled: this.rootActionsDisabled,
            tabOrder: this.state.tabOrder,
            tabScroller: this.tabScroller,
            onToggleSearch: () => {
              this.host.onToggleSearch();
            },
            onCloseSearch: () => {
              this.host.onCloseSearch();
            },
            onOpenImport: () => {
              this.host.onOpenImport();
            },
            onToggleListLayout: () => {
              this.host.onToggleListLayout();
            },
            onOpenSettings: () => {
              this.host.onOpenSettings();
            },
            onCloseDetailView: () => {
              this.host.onCloseDetailView();
            },
            onExitManage: () => {
              this.host.onExitManage();
            },
            onSearchChange: (value: string) => {
              this.host.onSearchChange(value);
            },
            onSelectTab: (mode: number) => {
              this.host.onSelectTab(mode);
            },
            onReorderTabs: (order: number[]) => {
              this.host.onReorderTabs(order);
            },
            onToggleSelectAll: () => {
              this.host.onToggleSelectAll();
            }
          })
        }
        .width('100%')
        .padding({ top: this.safeTop })
      }
      .width('100%')
    }
    .width('100%')
    .position({ x: 0, y: 0 })
    .zIndex(1)
  }
}
