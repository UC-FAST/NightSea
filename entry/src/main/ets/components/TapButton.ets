import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { Icon } from '../common/Icons';
import { Immersive } from '../common/Immersive';
import { DISABLED_ACTION_OPACITY } from '../common/library/LibraryConstants';

const GLASS_BACKDROP_BLUR: number = 14;

/**
 * 圆形图标按钮：热区（hitSize）与视觉圆底（visualSize）分离。
 *
 * 使用 Button 承载系统沉浸材质（Button 是官方支持 systemMaterial 的组件），
 * 材质不可用时自动退回原来的半透明白底；热区通过 responseRegion 保持不小于 44vp。
 */
@ComponentV2
export struct TapButton {
  @Param iconName: string = '';
  @Param hitSize: number = 44;
  /** 0 表示与 hitSize 相同；小于 hitSize 时圆底保持视觉尺寸、热区不缩小。 */
  @Param visualSize: number = 0;
  @Param bg: string = Theme.WHITE_045;
  /** 非透明时绘制 1vp 描边；浅色控制面用细边框区分白底。 */
  @Param edgeColor: string = Theme.TRANSPARENT;
  @Param iconSize: number = 22;
  @Param color: string = Theme.TEXT_1;
  /** 禁用态图标颜色；非空时与 color 交叉淡入淡出。 */
  @Param dimColor: string = '';
  @Param strokeWidth: number = Theme.ICON_STROKE_THIN;
  @Param useMaterial: boolean = true;
  /** 自绘底色下是否叠加背景模糊；不透明底色应关闭，避免圆角外出现模糊光晕。 */
  @Param blurBackdrop: boolean = true;
  /** 是否启用 Button 默认系统按压效果；调用方自行处理按压反馈时可关闭背景高亮。 */
  @Param useSystemPressEffect: boolean = true;
  /** 无障碍朗读文本，例如「打开设置」。 */
  @Param accessibilityLabel: string = '';
  /** 无障碍补充说明，例如当前播放模式。 */
  @Param accessibilityHint: string = '';
  /** 无障碍状态描述，例如「不可用」。 */
  @Param accessibilityStateText: string = '';
  /** 禁用态：整体淡出并阻止点击。 */
  @Param disabled: boolean = false;
  @Event onTap: () => void = () => {
  };
  @Event onPressDown: () => void = () => {
  };
  @Event onPressUp: () => void = () => {
  };

  @Local private disabledProgress: number = 0;

  aboutToAppear(): void {
    this.disabledProgress = this.disabled ? 1 : 0;
  }

  @Monitor('disabled')
  private onDisabledChanged(): void {
    this.getUIContext().animateTo({
      duration: Theme.D_DISABLED,
      curve: Theme.EASE
    }, () => {
      this.disabledProgress = this.disabled ? 1 : 0;
    });
  }

  private diameter(): number {
    return this.visualSize > 0 ? this.visualSize : this.hitSize;
  }

  private useSystemMaterial(): boolean {
    return this.useMaterial && this.bg !== Theme.TRANSPARENT && Immersive.isAvailable();
  }

  build() {
    Stack() {
      Button() {
        Row() {
          if (this.dimColor.length > 0) {
            Stack({ alignContent: Alignment.Center }) {
              Icon({
                name: this.iconName,
                iconSize: this.iconSize,
                color: this.color,
                strokeWidth: this.strokeWidth
              })
                .opacity(1 - this.disabledProgress)

              Icon({
                name: this.iconName,
                iconSize: this.iconSize,
                color: this.dimColor,
                strokeWidth: this.strokeWidth
              })
                .opacity(this.disabledProgress)
            }
            .width(this.iconSize)
            .height(this.iconSize)
          } else {
            Icon({
              name: this.iconName,
              iconSize: this.iconSize,
              color: this.color,
              strokeWidth: this.strokeWidth
            })
          }
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
      }
      .type(ButtonType.Normal)
      .stateEffect(this.useSystemPressEffect)
      .width(this.diameter())
      .height(this.diameter())
      .padding(0)
      .borderRadius(this.diameter() / 2)
      .backgroundColor(this.useSystemMaterial() ? Color.Transparent : this.bg)
      .border({
        width: this.edgeColor === Theme.TRANSPARENT ? 0 : Theme.HAIRLINE_WIDTH,
        color: this.edgeColor,
        radius: this.diameter() / 2
      })
      .systemMaterial(this.useSystemMaterial() ? Immersive.chrome() : undefined)
      // 自绘玻璃时补一层背板模糊；不透明底色关闭，避免圆角外出现模糊光晕
      .backdropBlur(this.useSystemMaterial() || !this.blurBackdrop ? 0 : GLASS_BACKDROP_BLUR)
      .accessibilityText(this.accessibilityLabel.length > 0
        ? this.accessibilityLabel
        : I18n.t('action_a11y'))
      .accessibilityDescription(this.accessibilityHint)
      .accessibilityStateDescription(this.disabled ? I18n.t('disabled_a11y') : this.accessibilityStateText)
      .responseRegion({
        x: -(this.hitSize - this.diameter()) / 2,
        y: -(this.hitSize - this.diameter()) / 2,
        width: this.hitSize,
        height: this.hitSize
      })
      .onTouch((event: TouchEvent) => {
        if (this.disabled) {
          return;
        }
        if (event.type === TouchType.Down) {
          this.onPressDown();
        } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
          this.onPressUp();
        }
      })
      .onClick(() => {
        if (this.disabled) {
          return;
        }
        this.onTap();
      })
    }
    .width(this.hitSize)
    .height(this.hitSize)
    .alignContent(Alignment.Center)
    .opacity(1 - this.disabledProgress * (1 - DISABLED_ACTION_OPACITY))
    .enabled(!this.disabled)
  }
}
