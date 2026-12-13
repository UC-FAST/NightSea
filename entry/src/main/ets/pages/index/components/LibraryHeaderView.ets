import { LibraryHeader } from '../../../components/library/LibraryHeader';
import { LibraryTabs } from '../../../components/library/LibraryTabs';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { LibrarySelection } from '../../../viewmodel/LibrarySelection';
import { PlaylistPickerController } from '../../../viewmodel/controllers/PlaylistPickerController';

@ComponentV2
export struct LibraryHeaderView {
  @Require @Param vm: PlayerViewModel;
  @Require @Param selection: LibrarySelection;
  @Require @Param picker: PlaylistPickerController;
  @Param searchText: string = '';
  @Param languageVersion: number = 0;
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
  @Event onToggleSelectAll: () => void = () => {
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
        onToggleSelectAll: () => {
          this.onToggleSelectAll();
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
