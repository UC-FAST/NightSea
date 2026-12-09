import { I18n } from '../../../common/I18n';
import { SheetHeader } from '../../../components/SheetHeader';
import { SortDirectionToggle, SortOptionRow } from '../../../components/SortControls';
import { resolveAscending, SortOptionSpec } from '../../../common/library/LibraryTypes';
import {
  SHEET_CONTENT_BOTTOM_PADDING, SHEET_SIDE_PADDING, SHEET_SORT_TOP_PADDING
} from '../../../common/LayoutConstants';

/** 通用排序面板：方向按钮只翻转，行点击按选项方向策略应用。 */
@ComponentV2
export struct SortOptionsSheet {
  @Param options: SortOptionSpec[] = [];
  @Param selectedMode: number = 0;
  @Param ascending: boolean = true;
  @Event onClose: () => void = () => {
  };
  @Event onToggleDirection: () => void = () => {
  };
  @Event onSelect: (mode: number, ascending: boolean) => void = () => {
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

  @Builder
  SortRow(opt: SortOptionSpec) {
    SortOptionRow({
      label: I18n.t(opt.labelKey),
      selected: this.selectedMode === opt.mode,
      onTap: () => {
        this.onSelect(opt.mode, resolveAscending(opt.onSelectDirection, this.ascending));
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

      ForEach(this.options, (opt: SortOptionSpec) => {
        this.SortRow(opt)
      }, (opt: SortOptionSpec) => `${opt.mode}`)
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
