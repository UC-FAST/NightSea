import { SongSortMode, sortModeFromNumber } from '../../../model/Song';
import { ALBUM_SORT_OPTIONS, SONG_SORT_OPTIONS } from '../../../common/library/LibraryTypes';
import { SortOptionsSheet } from './SortOptionsSheet';

/** 歌曲排序面板适配器：把通用选项模式转回 SongSortMode。 */
@ComponentV2
export struct SortSheet {
  @Param sortMode: number = 0;
  @Param ascending: boolean = true;
  /** 仅专辑二级页显示“音轨号”选项。 */
  @Param showTrackNumber: boolean = false;
  @Event onClose: () => void = () => {
  };
  @Event onToggleDirection: () => void = () => {
  };
  @Event onSelect: (mode: SongSortMode, ascending: boolean) => void = () => {
  };

  build() {
    SortOptionsSheet({
      options: this.showTrackNumber ? ALBUM_SORT_OPTIONS : SONG_SORT_OPTIONS,
      selectedMode: this.sortMode,
      ascending: this.ascending,
      onClose: () => {
        this.onClose();
      },
      onToggleDirection: () => {
        this.onToggleDirection();
      },
      onSelect: (mode: number, ascending: boolean) => {
        this.onSelect(sortModeFromNumber(mode), ascending);
      }
    })
  }
}
