import { I18n } from '../common/I18n';
import { Theme } from '../common/Theme';
import { Icon } from '../common/Icons';
import { ACTION_ROW_SIDE_PADDING, CHIP_HEIGHT, CHIP_WIDTH } from '../common/library/LibraryConstants';
import { SHEET_SORT_ROW_HEIGHT } from '../common/LayoutConstants';

@ComponentV2
export struct SortDirectionToggle {
  @Param ascending: boolean = true;
  @Event onToggle: () => void = () => {
  };

  build() {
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
        Icon({ name: 'check', iconSize: 18, color: Theme.ACCENT, strokeWidth: 2 })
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
