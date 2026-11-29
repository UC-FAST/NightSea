import { I18n } from '../../../common/I18n';
import { SheetHeader } from '../../../components/SheetHeader';
import { SortDirectionToggle, SortOptionRow } from '../../../components/SortControls';
import { PLAYLIST_SORT_OPTIONS, PlaylistSortOption } from '../../../common/library/LibraryTypes';
import {
  SHEET_CONTENT_BOTTOM_PADDING, SHEET_SIDE_PADDING, SHEET_SORT_TOP_PADDING
} from '../../../common/LayoutConstants';

/** 歌单根列表排序面板：名称/创建时间与升降序。 */
@Component
export struct PlaylistSortSheet {
  @Prop sortMode: number = 0;
  @Prop ascending: boolean = true;
  onClose: () => void = () => {
  };
  onToggleDirection: () => void = () => {
  };
  onSelect: (mode: number, ascending: boolean) => void = () => {
  };

  @Builder
  DirectionToggle() {
    SortDirectionToggle({
      ascending: this.ascending,
      onToggle: () => {
        this.onToggleDirection();
      }
    })
  }

  build() {
    Column() {
      SheetHeader({
        title: $r('app.string.sort_by'),
        onClose: () => {
          this.onClose();
        },
        trailing: (): void => {
          this.DirectionToggle()
        }
      })

      ForEach(PLAYLIST_SORT_OPTIONS, (opt: PlaylistSortOption) => {
        SortOptionRow({
          label: I18n.t(opt.labelKey),
          selected: this.sortMode === opt.mode,
          onTap: () => {
            const descending: boolean = opt.mode === 1;
            this.onSelect(opt.mode, descending ? false : this.ascending);
          }
        })
      }, (opt: PlaylistSortOption) => `${opt.mode}`)
    }
    .width('100%')
    .padding({
      left: SHEET_SIDE_PADDING,
      right: SHEET_SIDE_PADDING,
      top: SHEET_SORT_TOP_PADDING,
      bottom: SHEET_CONTENT_BOTTOM_PADDING
    })
  }
}
