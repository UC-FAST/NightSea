import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { SongSortMode } from '../../../model/Song';
import { Icon } from '../../../common/Icons';
import { SheetHeader } from '../../../components/SheetHeader';
import { SORT_OPTIONS, SortOption } from '../LibraryTypes';
import {
  ACTION_ROW_SIDE_PADDING, CHIP_HEIGHT, CHIP_WIDTH, SHEET_CONTENT_BOTTOM_PADDING, SHEET_SIDE_PADDING,
  SHEET_SORT_ROW_HEIGHT, SHEET_SORT_TOP_PADDING
} from '../LibraryConstants';

@Component
export struct SortSheet {
  @Prop sortMode: number = 0;
  @Prop ascending: boolean = true;
  onClose: () => void = () => {};
  onToggleDirection: () => void = () => {};
  onSelect: (mode: SongSortMode, ascending: boolean) => void = () => {};

  @Builder
  DirectionToggle() {
    Button({ type: ButtonType.Capsule, stateEffect: true }) {
      Icon({
        name: this.ascending ? 'sort-direction-asc' : 'sort-direction-desc',
        iconSize: 18,
        color: Theme.ACCENT,
        strokeWidth: 2
      })
    }
    .width(CHIP_WIDTH)
    .height(CHIP_HEIGHT)
    .padding(0)
    .backgroundColor(Theme.ACCENT_LT_GLOW)
    .border({ width: 1, color: Theme.STROKE_ACCENT })
    .accessibilityText(this.ascending ? I18n.t('sort_ascending') : I18n.t('sort_descending'))
    .onClick(() => {
      this.onToggleDirection();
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
        Row() {
          Text(I18n.t(opt.labelKey))
            .fontSize(Theme.F_LIST_TITLE)
            .fontColor(this.sortMode === opt.mode ? Theme.ACCENT : Theme.TEXT_2)
          Blank()
          if (this.sortMode === opt.mode) {
            Icon({ name: 'check', iconSize: 18, color: Theme.ACCENT, strokeWidth: 2 })
          }
        }
        .width('100%')
        .height(SHEET_SORT_ROW_HEIGHT)
        .padding({ left: ACTION_ROW_SIDE_PADDING, right: ACTION_ROW_SIDE_PADDING })
        .borderRadius(Theme.R_THUMB)
        .backgroundColor(this.sortMode === opt.mode ? Theme.ACCENT_LT_GLOW : Color.Transparent)
        .onClick(() => {
          const descending: boolean = opt.mode === SongSortMode.RECENT || opt.mode === SongSortMode.PLAY_COUNT;
          this.onSelect(opt.mode, descending ? false : this.ascending);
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
