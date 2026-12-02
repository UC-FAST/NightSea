import { LengthMetrics } from '@kit.ArkUI';
import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { TapButton } from './TapButton';

const DOT_SIZE: number = 6;
const DOT_GAP: number = 5;

/**
 * 播放页 / 歌词页共用顶部栏：居中双点页面指示 + 左侧收起按钮。
 * 指示点使用官方 IndicatorComponent，与 Swiper 共享控制器自动同步。
 */
@ComponentV2
export struct PlayerTopBar {
  /** true 表示当前展示歌词页（第二个点激活）。 */
  @Param lyricsActive: boolean = false;
  @Param backLabel: string = I18n.t('collapse');
  /** 横屏单页分栏没有翻页，隐藏双点指示器。 */
  @Param showDots: boolean = true;
  /** 与 Swiper 共享的外部导航点控制器，普通成员按引用传入，不能加 @Prop。 */
  @Param dotsController: IndicatorComponentController = new IndicatorComponentController();
  /** 投播入口：能力可用时显示，投播中高亮。 */
  @Param castVisible: boolean = false;
  @Param castActive: boolean = false;

  @Event onBack: () => void = () => {
  };

  @Event onCast: () => void = () => {
  };

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.showDots) {
        IndicatorComponent(this.dotsController)
          .count(2)
          .initialIndex(this.lyricsActive ? 1 : 0)
          .loop(false)
          .style(new DotIndicator()
            .itemWidth(DOT_SIZE)
            .itemHeight(DOT_SIZE)
            .selectedItemWidth(DOT_SIZE)
            .selectedItemHeight(DOT_SIZE)
            .color(Theme.TEXT_3)
            .selectedColor(Theme.ACCENT)
            .space(LengthMetrics.vp(DOT_GAP)))
      }

      Row() {
        TapButton({
          iconName: 'chevron-down',
          hitSize: Theme.HIT_SIZE,
            visualSize: Theme.CONTROL_VISUAL_SIZE,
          bg: Theme.CONTROL_BG,
          edgeColor: Theme.CONTROL_BORDER,
          iconSize: Theme.HEADER_ICON_PRIMARY,
          color: Theme.TEXT_1,
          useMaterial: true,
          accessibilityLabel: this.backLabel,
          onTap: () => {
            this.onBack();
          }
        })

        if (this.castVisible) {
          TapButton({
            iconName: 'cast',
            hitSize: Theme.HIT_SIZE,
          visualSize: Theme.CONTROL_VISUAL_SIZE,
            bg: this.castActive ? Theme.ACCENT_LT_GLOW : Theme.CONTROL_BG,
            edgeColor: Theme.CONTROL_BORDER,
            iconSize: 22,
            color: this.castActive ? Theme.ACCENT : Theme.TEXT_1,
            useMaterial: true,
            accessibilityLabel: I18n.t('cast'),
            onTap: () => {
              this.onCast();
            }
          })
        }
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.SpaceBetween)
    }
    .width('100%')
    .height(Theme.TOP_BAR_HEIGHT)
  }
}
