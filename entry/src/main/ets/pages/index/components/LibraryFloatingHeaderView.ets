import { Theme } from '../../../common/Theme';
import { LibraryViewState } from '../../../viewmodel/LibraryViewState';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { LibrarySelection } from '../../../viewmodel/LibrarySelection';
import { PlaylistPickerController } from '../../../viewmodel/controllers/PlaylistPickerController';
import { LibraryHeaderView } from './LibraryHeaderView';
import { LibraryActionRowView } from './LibraryActionRowView';

/** 悬浮页头的派生值与回调；由 Index 实现，组件只负责布局。 */
export interface LibraryFloatingHeaderHost {
  pageTitle: () => string;
  hideHeader: () => boolean;
  allSelected: () => boolean;
  detailView: () => boolean;
  playlistDetail: () => boolean;
  groupDetail: () => boolean;
  canRenamePlaylist: () => boolean;
  headerHeight: () => number;
  showActionRow: () => boolean;
  playAllText: () => string;
  showSource: () => boolean;
  showManage: () => boolean;
  sortIconName: () => string;
  onToggleSearch: () => void;
  onCloseSearch: () => void;
  onOpenImport: () => void;
  onToggleListLayout: () => void;
  onOpenSettings: () => void;
  onCloseDetailView: () => void;
  onSearchChange: (value: string) => void;
  onSelectTab: (mode: number) => void;
  onReorderTabs: (order: number[]) => void;
  onToggleSelectAll: () => void;
  onSource: () => void;
  onPlayAll: () => void;
  onSort: () => void;
  onManage: () => void;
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
            allSelected: this.host.allSelected(),
            searchText: this.state.searchText,
            languageVersion: this.languageVersion,
            title: this.host.pageTitle(),
            compact: this.compactScreen,
            hideHeader: this.host.hideHeader(),
            showSearchBar: this.state.showSearchBar,
            viewMode: this.state.viewMode,
            listRowsLayout: this.state.listRowsLayout,
            detailView: this.host.detailView(),
            playlistDetail: this.host.playlistDetail(),
            groupDetail: this.host.groupDetail(),
            canRenamePlaylist: this.host.canRenamePlaylist(),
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

        if (this.host.showActionRow()) {
          Column() {
            LibraryActionRowView({
              playAllText: this.host.playAllText(),
              showSource: this.host.showSource(),
              showManage: this.host.showManage(),
              sortIconName: this.host.sortIconName(),
              sourceFilter: this.state.sourceFilter,
              onSource: () => {
                this.host.onSource();
              },
              onPlayAll: () => {
                this.host.onPlayAll();
              },
              onSort: () => {
                this.host.onSort();
              },
              onManage: () => {
                this.host.onManage();
              }
            })
          }
          .width('100%')
        }
      }
      .width('100%')
    }
    .width('100%')
    .position({ x: 0, y: 0 })
    .zIndex(1)
  }
}
