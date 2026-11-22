import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { Icon } from '../../../common/Icons';
import { SheetHeader } from '../../../components/SheetHeader';
import { SOURCE_FILTER_OPTIONS, SourceFilterOption } from '../LibraryTypes';
import {
  ACTION_ROW_SIDE_PADDING, SHEET_CONTENT_BOTTOM_PADDING, SHEET_SIDE_PADDING, SHEET_SORT_ROW_HEIGHT,
  SHEET_SORT_TOP_PADDING
} from '../LibraryConstants';

@Component
export struct SourceFilterSheet {
  @Prop sourceFilter: number = 0;
  onClose: () => void = () => {};
  onSelect: (value: number) => void = () => {};

  build() {
    Column() {
      SheetHeader({
        title: $r('app.string.source_filter'),
        onClose: () => {
          this.onClose();
        }
      })

      ForEach(SOURCE_FILTER_OPTIONS, (opt: SourceFilterOption) => {
        Row() {
          Text(I18n.t(opt.labelKey))
            .fontSize(Theme.F_LIST_TITLE)
            .fontColor(this.sourceFilter === opt.value ? Theme.ACCENT : Theme.TEXT_2)
          Blank()
          if (this.sourceFilter === opt.value) {
            Icon({ name: 'check', iconSize: 18, color: Theme.ACCENT, strokeWidth: 2 })
          }
        }
        .width('100%')
        .height(SHEET_SORT_ROW_HEIGHT)
        .padding({ left: ACTION_ROW_SIDE_PADDING, right: ACTION_ROW_SIDE_PADDING })
        .borderRadius(Theme.R_THUMB)
        .backgroundColor(this.sourceFilter === opt.value ? Theme.ACCENT_LT_GLOW : Color.Transparent)
        .onClick(() => {
          this.onSelect(opt.value);
        })
      }, (opt: SourceFilterOption) => `${opt.value}`)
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
