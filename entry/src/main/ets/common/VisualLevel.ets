import { deviceInfo } from '@kit.BasicServicesKit';
import { uiMaterial } from '@kit.ArkUI';

/**
 * 沉浸光感等级。
 *
 * 系统按设备算力给出 EXQUISITE / GENTLE / SMOOTH 三档，并在系统设置中统一调整光感强弱；
 * 应用内自绘的毛玻璃无法直接套用系统材质，这里读取同一等级并映射到模糊半径，
 * 使背景与卡片的光感强度与系统保持一致；低版本或读取失败时回退到高算力档。
 */
export class VisualLevel {
  private static backgroundBlurValue: number = -1;
  private static glassBlurValue: number = -1;

  /** 背景封面模糊半径。 */
  static backgroundBlur(): number {
    if (VisualLevel.backgroundBlurValue < 0) {
      VisualLevel.backgroundBlurValue = VisualLevel.resolveBackgroundBlur();
    }
    return VisualLevel.backgroundBlurValue;
  }

  /** 玻璃卡背板模糊半径，约为背景的 1/3。 */
  static glassBlur(): number {
    if (VisualLevel.glassBlurValue < 0) {
      VisualLevel.glassBlurValue = Math.max(12, Math.round(VisualLevel.backgroundBlur() / 3));
    }
    return VisualLevel.glassBlurValue;
  }

  private static resolveBackgroundBlur(): number {
    if (deviceInfo.sdkApiVersion < 26) {
      return 72;
    }
    try {
      if (!uiMaterial.isImmersiveMaterialSupported()) {
        return 72;
      }
      const level: uiMaterial.MaterialLevel = uiMaterial.getGlobalMaterialLevel();
      if (level === uiMaterial.MaterialLevel.SMOOTH) {
        return 40;
      }
      if (level === uiMaterial.MaterialLevel.GENTLE) {
        return 56;
      }
      return 72;
    } catch (err) {
      return 72;
    }
  }
}
