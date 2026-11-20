import { uiMaterial } from '@kit.ArkUI';
import { Logger } from './Logger';
import { Theme } from './Theme';

/**
 * 沉浸光感接入层（API 26 ImmersiveMaterial）。
 *
 * 系统材质自带模糊、描边、阴影与随光线的折射，开启后不能再叠加 backdropBlur / 描边 / 阴影，
 * 否则会重复采样；材质实例按档位缓存，避免每次 build 新建对象触发重算。
 * 低版本设备、系统关闭光感或读取失败时统一返回 undefined，调用点自动退回自绘玻璃。
 *
 * 档位按官方建议取值：顶部悬浮 ULTRA_THIN、内容卡片 REGULAR、
 * 任意位置弹出卡片 THICK、底部弹层（半模态）ULTRA_THICK。
 */
export class Immersive {
  private static probed: boolean = false;
  private static available: boolean = false;
  private static chromeMaterial: uiMaterial.Material | undefined = undefined;
  private static controlMaterial: uiMaterial.Material | undefined = undefined;
  private static indexMaterial: uiMaterial.Material | undefined = undefined;
  private static cardMaterial: uiMaterial.Material | undefined = undefined;
  private static sheetMaterial: uiMaterial.Material | undefined = undefined;

  /**
   * 是否使用系统沉浸材质。
   * 系统材质只有深色档位，浅色下会发灰并自带阴影，改用自绘玻璃。
   */
  static isAvailable(): boolean {
    if (!Immersive.probed) {
      Immersive.probe();
    }
    return Immersive.available && Theme.isDark;
  }

  /** 顶部悬浮控件：极薄材质，带按压形变与光感反馈。 */
  static chrome(): uiMaterial.Material | undefined {
    if (!Immersive.isAvailable()) {
      return undefined;
    }
    if (Immersive.chromeMaterial === undefined) {
      Immersive.chromeMaterial = Immersive.create(uiMaterial.ImmersiveStyle.ULTRA_THIN, true, true);
    }
    return Immersive.chromeMaterial;
  }

  /** 小尺寸图标按钮：极薄材质，关闭按压形变与光效，避免按下瞬间出现白色方块。 */
  static control(): uiMaterial.Material | undefined {
    if (!Immersive.isAvailable()) {
      return undefined;
    }
    if (Immersive.controlMaterial === undefined) {
      Immersive.controlMaterial = Immersive.create(uiMaterial.ImmersiveStyle.ULTRA_THIN, false);
    }
    return Immersive.controlMaterial;
  }

  /** 字母索引条：薄材质，与字母气泡同档；连续拖拽不做形变。 */
  static index(): uiMaterial.Material | undefined {
    if (!Immersive.isAvailable()) {
      return undefined;
    }
    if (Immersive.indexMaterial === undefined) {
      Immersive.indexMaterial = Immersive.create(uiMaterial.ImmersiveStyle.THIN, false);
    }
    return Immersive.indexMaterial;
  }

  /** 内容卡片：常规厚度，不做交互动效，避免列表滚动时反复重绘。 */
  static card(): uiMaterial.Material | undefined {
    if (!Immersive.isAvailable()) {
      return undefined;
    }
    if (Immersive.cardMaterial === undefined) {
      Immersive.cardMaterial = Immersive.create(uiMaterial.ImmersiveStyle.REGULAR, false);
    }
    return Immersive.cardMaterial;
  }

  /** 底部弹层：超厚材质，保证大面板上的文字对比度。 */
  static sheet(): uiMaterial.Material | undefined {
    if (!Immersive.isAvailable()) {
      return undefined;
    }
    if (Immersive.sheetMaterial === undefined) {
      Immersive.sheetMaterial = Immersive.create(uiMaterial.ImmersiveStyle.ULTRA_THICK, false);
    }
    return Immersive.sheetMaterial;
  }

  private static create(style: uiMaterial.ImmersiveStyle, interactive: boolean,
    light: boolean = false): uiMaterial.Material {
    const options: uiMaterial.ImmersiveOptions = {
      style: style,
      applyShadow: true,
      interactive: interactive
    };
    if (light) {
      options.lightEffect = { color: Color.White };
    }
    return new uiMaterial.ImmersiveMaterial(options);
  }

  private static probe(): void {
    Immersive.probed = true;
    try {
      if (!uiMaterial.isImmersiveMaterialSupported()) {
        Immersive.available = false;
        Logger.info('Immersive', 'system material unsupported, fallback to self-drawn glass');
        return;
      }
      const info: uiMaterial.MaterialInfo = uiMaterial.getMaterialInfo();
      Immersive.available = info.state !== uiMaterial.MaterialState.DISABLE;
      Logger.info('Immersive', 'system material state=' + info.state.toString());
    } catch (err) {
      Immersive.available = false;
      Logger.warn('Immersive', 'read material info failed, fallback to self-drawn glass');
    }
  }
}
