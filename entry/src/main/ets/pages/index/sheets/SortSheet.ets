import { I18n } from '../../../common/I18n';
import { SongSortMode } from '../../../model/Song';
import { SheetHeader } from '../../../components/SheetHeader';
import { SortDirectionToggle, SortOptionRow } from '../../../components/SortControls';
import { SORT_OPTIONS, SortOption } from '../../../common/library/LibraryTypes';
import {
  SHEET_CONTENT_BOTTOM_PADDING, SHEET_SIDE_PADDING, SHEET_SORT_TOP_PADDING
} from '../../../common/LayoutConstants';

@Component
export struct SortSheet {
  @Prop sortMode: number = 0;
  @Prop ascending: boolean = true;
  onClose: () => void = () => {};
  onToggleDirection: () => void = () => {};
  onSelect: (mode: SongSortMode, ascending: boolean) => void = () => {};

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

      ForEach(SORT_OPTIONS, (opt: SortOption) => {
        SortOptionRow({
          label: I18n.t(opt.labelKey),
          selected: this.sortMode === opt.mode,
          onTap: () => {
            const descending: boolean = opt.mode === SongSortMode.RECENT || opt.mode === SongSortMode.PLAY_COUNT;
            this.onSelect(opt.mode, descending ? false : this.ascending);
          }
        })
      }, (opt: SortOption) => `${opt.mode}`)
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
