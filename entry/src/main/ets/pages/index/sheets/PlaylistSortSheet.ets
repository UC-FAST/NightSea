import { PLAYLIST_SORT_OPTIONS } from '../../../common/library/LibraryTypes';
import { SortOptionsSheet } from './SortOptionsSheet';

/** 歌单根列表排序面板：名称/创建时间与升降序。 */
@ComponentV2
export struct PlaylistSortSheet {
  @Param sortMode: number = 0;
  @Param ascending: boolean = true;
  @Event onClose: () => void = () => {
  };
  @Event onToggleDirection: () => void = () => {
  };
  @Event onSelect: (mode: number, ascending: boolean) => void = () => {
  };

  build() {
    SortOptionsSheet({
      options: PLAYLIST_SORT_OPTIONS,
      selectedMode: this.sortMode,
      ascending: this.ascending,
      onClose: () => {
        this.onClose();
      },
      onToggleDirection: () => {
        this.onToggleDirection();
      },
      onSelect: (mode: number, ascending: boolean) => {
        this.onSelect(mode, ascending);
      }
    })
  }
}
