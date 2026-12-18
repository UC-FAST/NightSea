import { Theme } from '../../common/Theme';
import { Icon } from '../../common/Icons';

const GLYPH_TRAILING_GAP: number = 12;

/** 设置行左侧图标（本地图标或系统 Symbol）。 */
@ComponentV2
export struct SettingGlyph {
  @Param name: string = '';
  @Param symbol: Resource | undefined = undefined;

  build() {
    if (this.symbol !== undefined) {
      SymbolGlyph(this.symbol)
        .fontSize(`${Theme.ICON_SIZE_DEFAULT}vp`)
        .fontColor([Theme.TEXT_2])
        .width(Theme.ICON_SIZE_DEFAULT)
        .height(Theme.ICON_SIZE_DEFAULT)
        .margin({ right: GLYPH_TRAILING_GAP })
        .accessibilityLevel('no')
    } else {
      Icon({
        name: this.name,
        iconSize: Theme.ICON_SIZE_DEFAULT,
        color: Theme.TEXT_2,
        strokeWidth: Theme.ICON_STROKE_THIN
      })
        .margin({ right: GLYPH_TRAILING_GAP })
        .accessibilityLevel('no')
    }
  }
}
