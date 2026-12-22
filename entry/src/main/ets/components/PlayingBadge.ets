import { Theme } from '../common/Theme';
import { iconFontWeight, iconSymbol, iconTranslateX } from '../common/Icons';

const ICON_SWITCH_MS: number = 160;
const ICON_SWITCH_SCALE: number = 0.72;

/** 封面左下角播放/暂停 badge：出现为 150ms 0→1 缩放淡入，消失 140ms 收缩淡出，图标切换 160ms 交叉缩放。 */
@ComponentV2
export struct PlayingBadge {
  @Param visible: boolean = false;
  @Param playing: boolean = false;
  @Param badgeSize: number = Theme.BADGE_SIZE_SMALL;
  @Param iconSize: number = Theme.BADGE_ICON_SMALL;
  @Param left: number = 0;
  @Param top: number = 0;

  @Local private badgeScale: number = 0;
  @Local private badgeOpacity: number = 0;
  @Local private showPause: boolean = false;
  /**
   * 是否已构建播放/暂停图标层。列表中绝大多数行从不显示 badge，
   * 只有首次需要显示时才创建两层图标，降低快速滚动时每行的节点数。
   */
  @Local private contentMounted: boolean = false;
  private visibilityTimer: number = -1;

  aboutToAppear(): void {
    // 列表项可能带着 visible=true 新建或重挂载：先归零，交给 onAppear 播放出现动画。
    this.badgeScale = 0;
    this.badgeOpacity = 0;
    this.showPause = this.playing;
    this.contentMounted = this.visible;
  }

  aboutToDisappear(): void {
    // 避免延迟动画在组件销毁后继续访问 UIContext。
    this.clearVisibilityTimer();
  }

  private clearVisibilityTimer(): void {
    if (this.visibilityTimer >= 0) {
      clearTimeout(this.visibilityTimer);
      this.visibilityTimer = -1;
    }
  }

  /**
   * 延后一帧再启动出现/消失动画。
   * 直接在 @Monitor('visible') 的同一帧调用动画，会被切歌时的列表项刷新吞掉，
   * 表现为 badge 直接出现/消失。
   */
  private scheduleVisibilityAnimation(visible: boolean): void {
    this.clearVisibilityTimer();
    this.visibilityTimer = setTimeout(() => {
      this.visibilityTimer = -1;
      if (visible) {
        this.showPause = this.playing;
        this.playAppear();
      } else {
        this.playDisappear();
      }
    }, 0);
  }

  @Monitor('playing')
  private onPlayingChanged(mon?: IMonitor): void {
    // 隐藏或退场中保持原图标：切歌时老徽标不再先翻成播放图标再消失；
    // 重新出现前由 scheduleVisibilityAnimation(true) 与 aboutToAppear 同步 showPause。
    if (!this.visible) {
      return;
    }
    if (this.showPause === this.playing) {
      return;
    }
    // 用显式 animateTo；原先依赖图标层 .animation 的写法在 V2 下不会产生过渡。
    this.getUIContext().animateTo({
      duration: ICON_SWITCH_MS,
      curve: Theme.EASE
    }, () => {
      this.showPause = this.playing;
    });
  }

  @Monitor('visible')
  private onVisibleChanged(mon?: IMonitor): void {
    if (this.visible) {
      // 与之前一致：图标层在出现动画前一帧就绪（此时 scale/opacity 仍为 0）。
      this.contentMounted = true;
    }
    this.scheduleVisibilityAnimation(this.visible);
  }

  private playAppear(): void {
    this.badgeScale = 0;
    this.badgeOpacity = 0;
    // 不使用 keyframeAnimateTo：切歌路径下关键帧会立即执行完，看不到动画。
    this.getUIContext().animateTo({
      duration: Theme.BADGE_APPEAR_MS,
      curve: Theme.EASE
    }, () => {
      this.badgeScale = 1;
      this.badgeOpacity = 1;
    });
  }

  private playDisappear(): void {
    this.getUIContext().animateTo({
      duration: Theme.BADGE_DISAPPEAR_MS,
      curve: Theme.BADGE_DISAPPEAR_CURVE
    }, () => {
      this.badgeScale = 0;
      this.badgeOpacity = 0;
    });
  }

  @Builder
  Glyph(name: string, strokeWidth: number) {
    SymbolGlyph(iconSymbol(name))
      .fontSize(`${this.iconSize}vp`)
      .fontWeight(iconFontWeight(strokeWidth))
      .fontColor([Theme.ON_ACCENT])
      .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      .width(this.iconSize)
      .height(this.iconSize)
      .translate({ x: iconTranslateX(name, this.iconSize), y: 0 })
      .accessibilityLevel('no')
  }

  build() {
    Row() {
      if (this.contentMounted) {
        Stack({ alignContent: Alignment.Center }) {
          Stack({ alignContent: Alignment.Center }) {
            this.Glyph('play', Theme.ICON_STROKE_BOLD)
          }
          .width(this.badgeSize)
          .height(this.badgeSize)
          .opacity(this.showPause ? 0 : 1)
          .scale({
            x: this.showPause ? ICON_SWITCH_SCALE : 1,
            y: this.showPause ? ICON_SWITCH_SCALE : 1
          })

          Stack({ alignContent: Alignment.Center }) {
            this.Glyph('pause', Theme.ICON_STROKE_THIN)
          }
          .width(this.badgeSize)
          .height(this.badgeSize)
          .opacity(this.showPause ? 1 : 0)
          .scale({
            x: this.showPause ? 1 : ICON_SWITCH_SCALE,
            y: this.showPause ? 1 : ICON_SWITCH_SCALE
          })
        }
        .width(this.badgeSize)
        .height(this.badgeSize)
      }
    }
    .width(this.badgeSize)
    .height(this.badgeSize)
    .justifyContent(FlexAlign.Center)
    .borderRadius(this.badgeSize / 2)
    .backgroundColor(Theme.ACCENT)
    .position({ x: this.left, y: this.top })
    .scale({ x: this.badgeScale, y: this.badgeScale })
    .opacity(this.badgeOpacity)
    .hitTestBehavior(HitTestMode.None)
    .accessibilityLevel('no')
    .onAppear(() => {
      if (this.visible) {
        this.scheduleVisibilityAnimation(true);
      }
    })
  }
}
