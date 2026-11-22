import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { Icon } from '../common/Icons';

const PAUSE_ICON_SCALE: number = 1.05;

/**
 * 统一播放按钮：主色实心圆底 + 白色播放/暂停三角，仅通过 diameter 改变尺寸。
 */
@Component
export struct PlayCircle {
  @Prop diameter: number = 44;
  /** 触控热区，默认与视觉尺寸一致；大于 diameter 时只扩大热区。 */
  @Prop hitSize: number = 0;
  @Prop playing: boolean = false;
  /** 无障碍朗读文本；为空时沿用播放/暂停文案。 */
  @Prop accessibilityLabel: string = '';
  onTap: () => void = () => {
  };

  private hit(): number {
    return this.hitSize > 0 ? this.hitSize : this.diameter;
  }

  private glyphSize(): number {
    return Math.round(this.diameter * (this.playing ? PAUSE_ICON_SCALE : 1));
  }

  build() {
    Stack() {
      Icon({
        name: this.playing ? 'pause' : 'play',
        iconSize: this.glyphSize(),
        color: Theme.ACCENT,
        strokeWidth: this.playing ? 1.2 : 2
      })
    }
    .width(this.hit())
    .height(this.hit())
    .alignContent(Alignment.Center)
    .accessibilityText(this.accessibilityLabel.length > 0
      ? this.accessibilityLabel
      : (this.playing ? I18n.t('pause') : I18n.t('play')))
    .onClick(() => {
      this.onTap();
    })
  }
}
