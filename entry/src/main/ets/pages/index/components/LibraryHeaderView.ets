import { LibraryHeader } from '../../../components/library/LibraryHeader';
import { LibraryTabs } from '../../../components/library/LibraryTabs';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { LibrarySelection } from '../../../viewmodel/LibrarySelection';
import { PlaylistPickerController } from '../../../viewmodel/controllers/PlaylistPickerController';

/** 页头的派生值与回调；由 Index 实现，组件只负责布局。 */
export interface LibraryHeaderHost {
  pageTitle: () => string;
  hideHeader: () => boolean;
  detailView: () => boolean;
  showDetailBack: () => boolean;
  showSettingsInDetail: () => boolean;
  playlistDetail: () => boolean;
  groupDetail: () => boolean;
  canRenamePlaylist: () => boolean;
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
}

@ComponentV2
export struct LibraryHeaderView {
  @Require @Param vm: PlayerViewModel;
  @Require @Param selection: LibrarySelection;
  @Require @Param picker: PlaylistPickerController;
  @Param searchText: string = '';
  @Param languageVersion: number = 0;
  @Param fontScaleVersion: number = 0;
  @Param title: string = '';
  @Param compact: boolean = false;
  @Param hideHeader: boolean = false;
  @Param showSearchBar: boolean = false;
  @Param viewMode: number = 0;
  @Param listRowsLayout: boolean = true;
  @Param detailView: boolean = false;
  @Param showDetailBack: boolean = true;
  @Param showSettingsInDetail: boolean = false;
  @Param playlistDetail: boolean = false;
  @Param groupDetail: boolean = false;
  @Param canRenamePlaylist: boolean = false;
  @Param rootActionsDisabled: boolean = false;
  @Param tabOrder: number[] = [];
  @Param tabScroller: ListScroller = new ListScroller();
  @Event onToggleSearch: () => void = () => {
  };
  @Event onCloseSearch: () => void = () => {
  };
  @Event onOpenImport: () => void = () => {
  };
  @Event onToggleListLayout: () => void = () => {
  };
  @Event onOpenSettings: () => void = () => {
  };
  @Event onCloseDetailView: () => void = () => {
  };
  @Event onExitManage: () => void = () => {
  };
  @Event onSearchChange: (value: string) => void = () => {
  };
  @Event onSelectTab: (mode: number) => void = () => {
  };
  @Event onReorderTabs: (order: number[]) => void = () => {
  };

  build() {
    Column() {
    if (!this.hideHeader) {
      LibraryHeader({
        vm: this.vm,
        searchText: this.searchText,
        title: this.title,
        compact: this.compact,
        showSearchBar: this.showSearchBar,
        manageMode: this.selection.manageMode,
        listRowsLayout: this.listRowsLayout,
        detailView: this.detailView,
        showDetailBack: this.showDetailBack,
        showSettingsInDetail: this.showSettingsInDetail,
        playlistDetail: this.playlistDetail,
        groupDetail: this.groupDetail,
        canRenamePlaylist: this.canRenamePlaylist,
        rootActionsDisabled: this.rootActionsDisabled,
        onExitManage: () => {
          this.onExitManage();
        },
        onOpenSongPicker: () => {
          this.picker.openSongPicker();
        },
        onOpenRenameSheet: () => {
          this.picker.openRenameSheet();
        },
        onToggleSearch: () => {
          this.onToggleSearch();
        },
        onCloseSearch: () => {
          this.onCloseSearch();
        },
        onOpenImport: () => {
          this.onOpenImport();
        },
        onToggleListLayout: () => {
          this.onToggleListLayout();
        },
        onOpenSettings: () => {
          this.onOpenSettings();
        },
        onCloseDetailView: () => {
          this.onCloseDetailView();
        },
        onSearchChange: (value: string) => {
          this.onSearchChange(value);
        }
      })
    }

    LibraryTabs({
      tabOrder: this.tabOrder,
      viewMode: this.viewMode,
      languageVersion: this.languageVersion,
      fontScaleVersion: this.fontScaleVersion,
      scroller: this.tabScroller,
      disabled: this.selection.manageMode,
      onSelect: (mode: number) => {
        this.onSelectTab(mode);
      },
      onReorder: (order: number[]) => {
        this.onReorderTabs(order);
      }
    })
    }
    .width('100%')
  }
}
