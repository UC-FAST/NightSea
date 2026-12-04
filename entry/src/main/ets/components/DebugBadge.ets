import { bundleManager } from '@kit.AbilityKit';

/** 右上角斜向 DEBUG 横幅：仅 Debug 构建显示，透明覆盖层不拦截任何触摸。 */
const BANNER_TEXT: string = 'DEBUG';
const BANNER_LENGTH: number = 108;
const BANNER_THICK: number = 16;
/** 横幅中心距窗口顶部/右侧的距离（vp），让出右上角状态栏与页头控件。 */
const BANNER_CORNER_INSET: number = 18;
/** 定位用外框边长（vp）：只用于把横幅钉在右上角，不裁剪横幅。 */
const BANNER_FRAME_SIZE: number = 120;
const BANNER_FONT_SIZE: number = 10;
const BANNER_COLOR: string = '#FFD400';
const BANNER_TEXT_COLOR: string = '#1A1400';

@ComponentV2
export struct DebugBadge {
  /** 是否为可调试（Debug）包；Release 包不渲染横幅。 */
  @Local private debugBuild: boolean = false;

  aboutToAppear(): void {
    try {
      const info: bundleManager.BundleInfo =
        bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION);
      this.debugBuild = info.appInfo.debug;
    } catch (err) {
      this.debugBuild = false;
    }
  }

  build() {
    Stack() {
      if (this.debugBuild) {
        Stack() {
          Text(BANNER_TEXT)
            .fontSize(BANNER_FONT_SIZE)
            .fontWeight(FontWeight.Bold)
            .fontColor(BANNER_TEXT_COLOR)
            .letterSpacing(1)
            .textAlign(TextAlign.Center)
            .width(BANNER_LENGTH)
            .height(BANNER_THICK)
            .backgroundColor(BANNER_COLOR)
            .rotate({ angle: 45 })
            .position({
              x: BANNER_FRAME_SIZE - BANNER_CORNER_INSET - BANNER_LENGTH / 2,
              y: BANNER_CORNER_INSET - BANNER_THICK / 2
            })
            .hitTestBehavior(HitTestMode.None)
        }
        .width(BANNER_FRAME_SIZE)
        .height(BANNER_FRAME_SIZE)
        .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .height('100%')
    .alignContent(Alignment.TopEnd)
    .hitTestBehavior(HitTestMode.None)
    .accessibilityLevel('no-hide-descendants')
    .zIndex(1000)
  }
}
