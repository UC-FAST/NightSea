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
  @Param allSelected: boolean = false;
  @Param searchText: string = '';
  @Param languageVersion: number = 0;
  @Param title: string = '';
  @Param compact: boolean = false;
  @Param hideHeader: boolean = false;
  @Param showSearchBar: boolean = false;
  @Param viewMode: number = 0;
  @Param listRowsLayout: boolean = true;
  @Param detailView: boolean = false;
  @Param playlistDetail: boolean = false;
  @Param groupDetail: boolean = false;
  @Param canRenamePlaylist: boolean = false;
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
        languageVersion: this.languageVersion,
        title: this.title,
        compact: this.compact,
        showSearchBar: this.showSearchBar,
        showSongPicker: this.picker.showSongPicker,
        manageMode: this.selection.manageMode,
        viewMode: this.viewMode,
        listRowsLayout: this.listRowsLayout,
        allSelected: this.allSelected,
        detailView: this.detailView,
        playlistDetail: this.playlistDetail,
        groupDetail: this.groupDetail,
        canRenamePlaylist: this.canRenamePlaylist,
        onCloseSongPicker: () => {
          this.picker.closeSongPicker();
        },
        onExitManage: () => {
          this.selection.exit();
        },
        onConfirmSongPicker: () => {
          this.picker.confirmSongPicker();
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

    if (!this.selection.manageMode && !this.picker.showSongPicker) {
      LibraryTabs({
        tabOrder: this.tabOrder,
        viewMode: this.viewMode,
        languageVersion: this.languageVersion,
        scroller: this.tabScroller,
        onSelect: (mode: number) => {
          this.onSelectTab(mode);
        },
        onReorder: (order: number[]) => {
          this.onReorderTabs(order);
        }
      })
    }
    }
    .width('100%')
  }
}
