import { I18n } from '../common/I18n';
import { Theme } from '../common/Theme';
import { Icon } from '../common/Icons';
import { ACTION_ROW_SIDE_PADDING, CHIP_HEIGHT } from '../common/library/LibraryConstants';
import { SHEET_SORT_ROW_HEIGHT } from '../common/LayoutConstants';

/** 排序方向：主色实心圆形按钮 + 白色箭头。 */
@ComponentV2
export struct SortDirectionToggle {
  @Param ascending: boolean = true;
  @Param scaleY: number = 1;
  @Event onToggle: () => void = () => {
  };

  build() {
    Button({ type: ButtonType.Circle, stateEffect: true }) {
      Stack() {
        Icon({
          name: 'sort',
          iconSize: Theme.ICON_SIZE_SMALL,
          color: Theme.ON_ACCENT,
          strokeWidth: Theme.ICON_STROKE_BOLD
        })
      }
      .scale({ x: 1, y: this.scaleY })
    }
    .width(CHIP_HEIGHT)
    .height(CHIP_HEIGHT)
    .padding(0)
    .backgroundColor(Theme.ACCENT)
    .responseRegion({
      x: -(Theme.HIT_SIZE - CHIP_HEIGHT) / 2,
      y: -(Theme.HIT_SIZE - CHIP_HEIGHT) / 2,
      width: Theme.HIT_SIZE,
      height: Theme.HIT_SIZE
    })
    .accessibilityText(this.ascending ? I18n.t('sort_ascending') : I18n.t('sort_descending'))
    .onClick(() => {
      this.onToggle();
    })
  }
}

@ComponentV2
export struct SortOptionRow {
  @Param label: string = '';
  @Param selected: boolean = false;
  @Event onTap: () => void = () => {
  };

  build() {
    Row() {
      Text(this.label)
        .fontSize(Theme.F_LIST_TITLE)
        .fontColor(this.selected ? Theme.ACCENT : Theme.TEXT_2)
      Blank()
      if (this.selected) {
        Icon({ name: 'check', iconSize: Theme.ICON_SIZE_SMALL, color: Theme.ACCENT, strokeWidth: Theme.ICON_STROKE_BOLD })
      }
    }
    .width('100%')
    .height(SHEET_SORT_ROW_HEIGHT)
    .padding({ left: ACTION_ROW_SIDE_PADDING, right: ACTION_ROW_SIDE_PADDING })
    .borderRadius(Theme.R_THUMB)
    .backgroundColor(this.selected ? Theme.ACCENT_LT_GLOW : Color.Transparent)
    .onClick(() => {
      this.onTap();
    })
  }
}
