import { I18n } from '../common/I18n';
import { Theme } from '../common/Theme';

const INFO_LABEL_WIDTH_ZH: number = 76;
const INFO_LABEL_WIDTH_EN: number = 104;
const INFO_ROW_PADDING: number = 7;

@ComponentV2
export struct SongInfoRow {
  @Param rowLabel: string = '';
  @Param rowValue: string = '';

  private labelWidth(): number {
    return I18n.isEnglish() ? INFO_LABEL_WIDTH_EN : INFO_LABEL_WIDTH_ZH;
  }

  private displayValue(): string {
    return this.rowValue.length > 0 ? this.rowValue : I18n.t('unknown');
  }

  private accessibilityLabel(): string {
    return `${this.rowLabel}${I18n.t('clause_separator')}${this.displayValue()}`;
  }

  build() {
    Row() {
      Text(this.rowLabel)
        .width(this.labelWidth())
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_3)
      Text(this.displayValue())
        .layoutWeight(1)
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_1)
        .textAlign(TextAlign.End)
        .copyOption(CopyOptions.LocalDevice)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ top: INFO_ROW_PADDING, bottom: INFO_ROW_PADDING })
    .accessibilityText(this.accessibilityLabel())
    .accessibilityGroup(true)
    .accessibilityLevel('yes')
  }
}
