import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { Icon } from '../common/Icons';

const GLYPH_SIZE_RATIO: number = 20 / 44;
const GLYPH_MIN_SIZE: number = 12;

/**
 * 统一播放按钮：官方圆形 Button 承载主色实心圆底 + 白色播放/暂停三角，仅通过 diameter 改变尺寸。
 */
@ComponentV2
export struct PlayCircle {
  @Param diameter: number = 44;
  /** 触控热区，默认与视觉尺寸一致；大于 diameter 时只扩大热区。 */
  @Param hitSize: number = 0;
  @Param playing: boolean = false;
  /** 不可用状态：灰色圆底与灰色图标，调用方仍负责拦截点击。 */
  @Param dimmed: boolean = false;
  /** 无障碍朗读文本；为空时沿用播放/暂停文案。 */
  @Param accessibilityLabel: string = '';
  @Event onTap: () => void = () => {
  };
  @Event onPressDown: () => void = () => {
  };
  @Event onPressUp: () => void = () => {
  };

  private hit(): number {
    return this.hitSize > 0 ? this.hitSize : this.diameter;
  }

  private glyphSize(): number {
    return Math.max(GLYPH_MIN_SIZE, Math.round(this.diameter * GLYPH_SIZE_RATIO));
  }

  build() {
    Button({ type: ButtonType.Circle, stateEffect: false }) {
      Stack() {
        // 正常态层：主色圆底 + 白色图标
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width(this.diameter)
            .height(this.diameter)
            .borderRadius(this.diameter / 2)
            .backgroundColor(Theme.ACCENT)

          Icon({
            name: this.playing ? 'pause' : 'play',
            iconSize: this.glyphSize(),
            color: Theme.ON_ACCENT,
            strokeWidth: this.playing ? 1.2 : 2
          })
        }
        .width(this.diameter)
        .height(this.diameter)
        .opacity(this.dimmed ? 0 : 1)
        .animation({ duration: Theme.D_DISABLED, curve: Theme.EASE })

        // 置灰态层：WHITE_08 圆底 + TEXT_3 图标
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width(this.diameter)
            .height(this.diameter)
            .borderRadius(this.diameter / 2)
            .backgroundColor(Theme.WHITE_08)

          Icon({
            name: this.playing ? 'pause' : 'play',
            iconSize: this.glyphSize(),
            color: Theme.TEXT_3,
            strokeWidth: this.playing ? 1.2 : 2
          })
        }
        .width(this.diameter)
        .height(this.diameter)
        .opacity(this.dimmed ? 1 : 0)
        .animation({ duration: Theme.D_DISABLED, curve: Theme.EASE })
      }
      .width(this.diameter)
      .height(this.diameter)
    }
    .width(this.hit())
    .height(this.hit())
    .padding(0)
    .backgroundColor(Color.Transparent)
    .borderRadius(this.hit() / 2)
    .accessibilityText(this.accessibilityLabel.length > 0
      ? this.accessibilityLabel
      : (this.playing ? I18n.t('pause') : I18n.t('play')))
    .accessibilityStateDescription(this.dimmed ? I18n.t('disabled_a11y') : '')
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.onPressDown();
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.onPressUp();
      }
    })
    .onClick(() => {
      this.onTap();
    })
  }
}
