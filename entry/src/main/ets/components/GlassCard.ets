import { Theme } from '../common/Theme';
import { VisualLevel } from '../common/VisualLevel';
import { Immersive } from '../common/Immersive';

const GLASS_GRADIENT_ANGLE: number = 160;
const GLASS_BORDER_WIDTH: number = Theme.HAIRLINE_WIDTH;
const GLASS_BORDER_WIDTH_MATERIAL: number = 0.5;
const GLASS_SHADOW_RADIUS: number = 30;
const GLASS_SHADOW_OFFSET_Y: number = 10;

/**
 * 玻璃面。
 *
 * 开启沉浸光感（API 26 ImmersiveMaterial）后交给系统材质渲染：模糊、描边、阴影与折射
 * 都由系统按设备算力和用户光感档位统一给出，这里不再叠加渐变、1vp 描边与 backdropBlur，
 * 否则会重复采样。系统材质不可用时退回自绘方案：
 * 一层渐变 + 1vp 描边 + 一层外阴影 + 背板模糊，24vp 模糊让底下的蓝色光晕透上来。
 */
@ComponentV2
export struct GlassCard {
  @BuilderParam content: () => void;
  @Param radius: number = Theme.R_CARD;

  private hasMaterial(): boolean {
    return Immersive.isAvailable();
  }

  private lightMode(): boolean {
    return !Theme.isDark;
  }

  build() {
    Column() {
      this.content()
    }
    .width('100%')
    .borderRadius(this.radius)
    .clip(true)
    .systemMaterial(Immersive.card())
    .backgroundColor(this.hasMaterial() || this.lightMode() ? Theme.CARD_BG : Color.Transparent)
    .linearGradient(this.hasMaterial() || this.lightMode()
      ? { angle: GLASS_GRADIENT_ANGLE, colors: [[Color.Transparent, 0.0], [Color.Transparent, 1.0]] }
      : { angle: GLASS_GRADIENT_ANGLE, colors: [[Theme.GLASS_L2, 0.0], [Theme.GLASS_L1, 1.0]] })
    .border({
      width: this.hasMaterial() ? GLASS_BORDER_WIDTH_MATERIAL : GLASS_BORDER_WIDTH,
      color: Theme.STROKE,
      radius: this.radius
    })
    .shadow({
      radius: this.hasMaterial() ? 0 : (this.lightMode() ? 14 : GLASS_SHADOW_RADIUS),
      color: Theme.SHADOW_CARD,
      offsetX: 0,
      offsetY: this.lightMode() ? 4 : GLASS_SHADOW_OFFSET_Y
    })
    .backdropBlur(this.hasMaterial() || this.lightMode() ? 0 : VisualLevel.glassBlur())
  }
}
