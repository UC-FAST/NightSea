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

  @Local private dimProgress: number = 0;

  aboutToAppear(): void {
    this.dimProgress = this.dimmed ? 1 : 0;
  }

  @Monitor('dimmed')
  private onDimmedChanged(): void {
    this.getUIContext().animateTo({
      duration: Theme.D_DISABLED,
      curve: Theme.EASE
    }, () => {
      this.dimProgress = this.dimmed ? 1 : 0;
    });
  }

  private hit(): number {
    return this.hitSize > 0 ? this.hitSize : this.diameter;
  }

  private glyphSize(): number {
    return Math.max(GLYPH_MIN_SIZE, Math.round(this.diameter * GLYPH_SIZE_RATIO));
  }

  build() {
    Button({ type: ButtonType.Circle, stateEffect: false }) {
      Stack() {
        Column()
          .width(this.diameter)
          .height(this.diameter)
          .borderRadius(this.diameter / 2)
          .backgroundColor(Theme.ACCENT)
          .opacity(1 - this.dimProgress)

        Column()
          .width(this.diameter)
          .height(this.diameter)
          .borderRadius(this.diameter / 2)
          .backgroundColor(Theme.WHITE_08)
          .opacity(this.dimProgress)

        Stack({ alignContent: Alignment.Center }) {
          Icon({
            name: this.playing ? 'pause' : 'play',
            iconSize: this.glyphSize(),
            color: Theme.ON_ACCENT,
            strokeWidth: this.playing ? 1.2 : 2
          })
            .opacity(1 - this.dimProgress)

          Icon({
            name: this.playing ? 'pause' : 'play',
            iconSize: this.glyphSize(),
            color: Theme.TEXT_3,
            strokeWidth: this.playing ? 1.2 : 2
          })
            .opacity(this.dimProgress)
        }
        .width(this.diameter)
        .height(this.diameter)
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
