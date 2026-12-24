import { I18n } from '../common/I18n';
import { Theme } from '../common/Theme';
import {
  HEADER_CONTROL_SIZE, SEARCH_CARET_WIDTH, SEARCH_CLEAR_ICON_SIZE, SEARCH_ICON_SIZE
} from '../common/library/LibraryConstants';

/** 统一搜索输入框；内边距和取消按钮样式由调用方外层决定。 */
@ComponentV2
export struct SearchField {
  @Param value: string = '';
  @Param inputId: string = '';
  @Param surfaceColor: string = Theme.WHITE_06;
  @Param placeholder: string = '';

  @Event onValueChange: (value: string) => void = () => {};

  private placeholderRes(): ResourceStr {
    return this.placeholder.length > 0 ? this.placeholder : $r('app.string.search_placeholder');
  }

  build() {
    Row() {
      Search({ value: this.value, placeholder: this.placeholderRes() })
        .id(this.inputId)
        .layoutWeight(1)
        .height(HEADER_CONTROL_SIZE)
        .backgroundColor(this.surfaceColor)
        .borderRadius(Theme.R_FULL)
        .border({ width: Theme.HAIRLINE_WIDTH, color: Theme.STROKE })
        .fontColor(Theme.TEXT_1)
        .textFont({ size: Theme.F_SECONDARY })
        .placeholderColor(Theme.TEXT_3)
        .placeholderFont({ size: Theme.F_SECONDARY })
        .caretStyle({ width: SEARCH_CARET_WIDTH, color: Theme.ACCENT })
        .enterKeyType(EnterKeyType.Search)
        .searchIcon({ size: SEARCH_ICON_SIZE, color: Theme.TEXT_3 })
        .cancelButton({
          style: CancelButtonStyle.INPUT,
          icon: { size: SEARCH_CLEAR_ICON_SIZE, color: Theme.TEXT_2 }
        })
        .accessibilityText(I18n.t('search_a11y'))
        .accessibilityLevel('yes')
        .onChange((value: string) => {
          this.onValueChange(value);
        })
    }
    .width('100%')
    .height(HEADER_CONTROL_SIZE)
    .alignItems(VerticalAlign.Center)
  }
}
