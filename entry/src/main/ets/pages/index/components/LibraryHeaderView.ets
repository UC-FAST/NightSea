import { LibraryHeader } from '../../../components/library/LibraryHeader';
import { LibraryTabs } from '../../../components/library/LibraryTabs';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { LibrarySelection } from '../../../viewmodel/LibrarySelection';
import { PlaylistPickerController } from '../../../viewmodel/controllers/PlaylistPickerController';

@Component
export struct LibraryHeaderView {
  @ObjectLink vm: PlayerViewModel;
  @ObjectLink selection: LibrarySelection;
  @ObjectLink picker: PlaylistPickerController;
  @Prop allSelected: boolean = false;
  @Prop searchText: string = '';
  @Prop languageVersion: number = 0;
  @Prop title: string = '';
  @Prop compact: boolean = false;
  @Prop hideHeader: boolean = false;
  @Prop showSearchBar: boolean = false;
  @Prop viewMode: number = 0;
  @Prop listRowsLayout: boolean = true;
  @Prop detailView: boolean = false;
  @Prop playlistDetail: boolean = false;
  @Prop groupDetail: boolean = false;
  @Prop canRenamePlaylist: boolean = false;
  tabOrder: number[] = [];
  tabScroller: ListScroller = new ListScroller();
  onToggleSearch: () => void = () => {
  };
  onCloseSearch: () => void = () => {
  };
  onOpenImport: () => void = () => {
  };
  onToggleListLayout: () => void = () => {
  };
  onOpenSettings: () => void = () => {
  };
  onCloseDetailView: () => void = () => {
  };
  onSearchChange: (value: string) => void = () => {
  };
  onSelectTab: (mode: number) => void = () => {
  };
  onReorderTabs: (order: number[]) => void = () => {
  };
  onToggleSelectAll: () => void = () => {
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
