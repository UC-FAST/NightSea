import { I18n } from '../../common/I18n';
import { NAS_TAB_ANIM_MS, TAB_REORDER_CLICK_GUARD_MS, TAB_REORDER_IDLE_RESET_MS } from '../../common/TabTiming';
import { Theme } from '../../common/Theme';
import { LibraryView, VIEW_TABS } from '../../common/library/LibraryTypes';
import {
  DISABLED_ACTION_OPACITY, HEADER_CONTROL_SIZE,
  TAB_BAR_TOP_MARGIN, TAB_ITEM_HORIZONTAL_MARGIN, TAB_ITEM_HORIZONTAL_PADDING,
  TAB_ITEM_VERTICAL_PADDING, VIEW_TAB_FADE_WIDTH
} from '../../common/library/LibraryConstants';

const TAB_PRESS_MS: number = 90;
const TAB_RETURN_MS: number = 150;
const TAB_PRESS_SCALE: number = 0.92;
const TAB_HIGHLIGHT_ANIM_MS: number = 200;

@ComponentV2
export struct LibraryTabs {
  @Param tabOrder: number[] = [];
  @Param viewMode: number = 0;
  @Param languageVersion: number = 0;
  @Param fontScaleVersion: number = 0;
  @Param scroller: ListScroller = new ListScroller();
  @Param disabled: boolean = false;
  @Event onSelect: (mode: number) => void = () => {};
  @Event onReorder: (order: number[]) => void = () => {};
  @Local private displayOrder: number[] = [];
  @Local private reordering: boolean = false;
  @Local private animatingMode: number = -1;
  @Local private tabScale: number = 1;
  /** 标签栏高度（vp）：随实际字号行高自适应，默认不低于 HEADER_CONTROL_SIZE。 */
  @Local private tabBarHeight: number = HEADER_CONTROL_SIZE;
  /** NAS 标签当前动画宽度（vp）；0 表示完全收起。 */
  @Local private nasTabWidth: number = 0;
  /** NAS 标签当前左右外边距（vp），随宽度同步收起/展开。 */
  @Local private nasItemMargin: number = 0;
  private tabAnimToken: number = 0;
  private suppressClick: boolean = false;
  private suppressClickTimer: number = -1;
  /** NAS 标签完整宽度（vp），按当前文案与字体测量。 */
  private nasTabFullWidth: number = 0;
  /** NAS 目标可见状态：区分显隐动画与普通重排。 */
  private nasTargetVisible: boolean = false;
  /** 防止旧动画的 onFinish 覆盖新状态。 */
  private nasAnimToken: number = 0;
  /** 首次出现时先渲染 0 宽，再延迟一帧启动宽度动画。 */
  private nasAppearTimer: number = -1;
  /** 正在执行消失收缩，防止重复 tabOrder 更新重启动画。 */
  private nasHiding: boolean = false;
  /** 延迟一帧启动收缩，等父层 tabOrder 更新先落地。 */
  private nasHideTimer: number = -1;
  /** 收缩完成兜底，避免 onFinish 未触发时 NAS 项永久残留。 */
  private nasHideDoneTimer: number = -1;

  aboutToAppear(): void {
    this.displayOrder = this.tabOrder.slice();
    this.updateTabBarHeight();
    this.nasTargetVisible = this.displayOrder.indexOf(LibraryView.NAS) >= 0;
    if (this.nasTargetVisible) {
      this.nasTabFullWidth = this.measureNasTabWidth();
      this.nasTabWidth = this.nasTabFullWidth;
      this.nasItemMargin = TAB_ITEM_HORIZONTAL_MARGIN;
    }
  }

  aboutToDisappear(): void {
    this.tabAnimToken++;
    this.nasAnimToken++;
    this.clearNasAppearTimer();
    this.clearNasHideTimers();
    if (this.suppressClickTimer >= 0) {
      clearTimeout(this.suppressClickTimer);
      this.suppressClickTimer = -1;
    }
  }

  private clearNasAppearTimer(): void {
    if (this.nasAppearTimer >= 0) {
      clearTimeout(this.nasAppearTimer);
      this.nasAppearTimer = -1;
    }
  }

  private clearNasHideTimers(): void {
    if (this.nasHideTimer >= 0) {
      clearTimeout(this.nasHideTimer);
      this.nasHideTimer = -1;
    }
    if (this.nasHideDoneTimer >= 0) {
      clearTimeout(this.nasHideDoneTimer);
      this.nasHideDoneTimer = -1;
    }
  }

  private measureNasTabWidth(): number {
    const ui = this.getUIContext();
    const textWidthPx: number = ui.getMeasureUtils().measureText({
      textContent: I18n.t(VIEW_TABS[LibraryView.NAS]),
      fontSize: Theme.F_TAB,
      fontWeight: FontWeight.Medium
    });
    const textWidthVp: number = ui.px2vp(textWidthPx);
    const fallback: number = Theme.F_TAB * 2;
    return Math.ceil(textWidthVp > 0 ? textWidthVp : fallback) +
      TAB_ITEM_HORIZONTAL_PADDING * 2;
  }

  /** 按当前字号实际行高计算标签栏高度，避免最大字号下标签文字被固定高度压偏或裁剪。 */
  private updateTabBarHeight(): void {
    const ui = this.getUIContext();
    const measured: SizeOptions = ui.getMeasureUtils().measureTextSize({
      textContent: I18n.t(VIEW_TABS[LibraryView.NAS]),
      fontSize: Theme.F_TAB,
      fontWeight: FontWeight.Medium
    });
    const rawHeight: Length | undefined = measured.height;
    let textHeightVp: number = 0;
    if (typeof rawHeight === 'number') {
      textHeightVp = ui.px2vp(rawHeight);
    }
    const contentHeight: number = textHeightVp > 0
      ? Math.ceil(textHeightVp) + TAB_ITEM_VERTICAL_PADDING * 2
      : HEADER_CONTROL_SIZE;
    this.tabBarHeight = Math.max(HEADER_CONTROL_SIZE, contentHeight);
  }

  /** 语言或系统字号缩放变化后重测 NAS 标签宽度，避免仍沿用旧字号下的宽度。 */
  private refreshNasTabWidth(): void {
    if (this.nasHiding || !this.nasTargetVisible ||
      this.displayOrder.indexOf(LibraryView.NAS) < 0) {
      return;
    }
    this.nasTabFullWidth = this.measureNasTabWidth();
    this.nasTabWidth = this.nasTabFullWidth;
    this.nasItemMargin = TAB_ITEM_HORIZONTAL_MARGIN;
  }

  private startNasAppear(next: number[]): void {
    const token: number = ++this.nasAnimToken;
    this.clearNasAppearTimer();
    this.clearNasHideTimers();
    this.nasHiding = false;
    this.nasTargetVisible = true;
    this.nasTabFullWidth = this.measureNasTabWidth();

    if (this.displayOrder.indexOf(LibraryView.NAS) < 0) {
      this.nasTabWidth = 0;
      this.nasItemMargin = 0;
      this.displayOrder = next;
      this.nasAppearTimer = setTimeout(() => {
        this.nasAppearTimer = -1;
        if (token !== this.nasAnimToken) {
          return;
        }
        this.getUIContext().animateTo({
          duration: NAS_TAB_ANIM_MS,
          curve: Theme.EASE
        }, () => {
          this.nasTabWidth = this.nasTabFullWidth;
          this.nasItemMargin = TAB_ITEM_HORIZONTAL_MARGIN;
        });
      }, 0);
      return;
    }

    this.displayOrder = next;
    this.getUIContext().animateTo({
      duration: NAS_TAB_ANIM_MS,
      curve: Theme.EASE
    }, () => {
      this.nasTabWidth = this.nasTabFullWidth;
      this.nasItemMargin = TAB_ITEM_HORIZONTAL_MARGIN;
    });
  }

  private startNasDisappear(): void {
    const token: number = ++this.nasAnimToken;
    this.clearNasAppearTimer();
    this.clearNasHideTimers();
    this.nasTargetVisible = false;
    this.nasHiding = true;

    if (this.displayOrder.indexOf(LibraryView.NAS) < 0) {
      this.nasTabWidth = 0;
      this.nasItemMargin = 0;
      this.nasHiding = false;
      return;
    }
    if (this.nasTabWidth <= 0) {
      this.finishNasDisappear(token);
      return;
    }

    // 让父层 tabOrder 更新先落地一帧，再启动宽度收缩，避免同帧更新被直接跳过。
    this.nasHideTimer = setTimeout(() => {
      this.nasHideTimer = -1;
      if (token !== this.nasAnimToken) {
        return;
      }
      this.getUIContext().animateTo({
        duration: NAS_TAB_ANIM_MS,
        curve: Theme.EASE,
        onFinish: () => {
          this.finishNasDisappear(token);
        }
      }, () => {
        this.nasTabWidth = 0;
        this.nasItemMargin = 0;
      });
    }, 0);

    // onFinish 未触发时也要完成移除，避免 0 宽 NAS 项永久留在 displayOrder。
    this.nasHideDoneTimer = setTimeout(() => {
      this.nasHideDoneTimer = -1;
      this.finishNasDisappear(token);
    }, NAS_TAB_ANIM_MS + 40);
  }

  private finishNasDisappear(token: number): void {
    if (token !== this.nasAnimToken) {
      return;
    }
    this.clearNasHideTimers();
    this.nasTabWidth = 0;
    this.nasItemMargin = 0;
    if (this.tabOrder.indexOf(LibraryView.NAS) < 0) {
      this.displayOrder = this.tabOrder.slice();
    }
    this.nasHiding = false;
  }

  private resetTabAnimation(): void {
    this.tabAnimToken++;
    this.animatingMode = -1;
    this.tabScale = 1;
  }

  private tabDown(mode: number): void {
    if (this.disabled || this.suppressClick || this.reordering) {
      return;
    }
    this.tabAnimToken++;
    this.animatingMode = mode;
    this.getUIContext().animateTo({
      duration: TAB_PRESS_MS,
      curve: Theme.EASE
    }, () => {
      this.tabScale = TAB_PRESS_SCALE;
    });
  }

  private tabUp(mode: number): void {
    if (this.animatingMode !== mode) {
      return;
    }
    const token: number = ++this.tabAnimToken;
    this.getUIContext().animateTo({
      duration: TAB_RETURN_MS,
      curve: Theme.EASE,
      onFinish: () => {
        if (token !== this.tabAnimToken) {
          return;
        }
        this.tabScale = 1;
        this.animatingMode = -1;
      }
    }, () => {
      this.tabScale = 1;
    });
  }

  @Monitor('languageVersion', 'fontScaleVersion')
  onTabMetricsChanged(mon?: IMonitor): void {
    this.updateTabBarHeight();
    this.refreshNasTabWidth();
  }

  @Monitor('tabOrder')
  onTabOrderChanged(mon?: IMonitor): void {
    if (this.reordering) {
      return;
    }
    const next: number[] = this.tabOrder.slice();
    const hasNas: boolean = next.indexOf(LibraryView.NAS) >= 0;
    const displayHasNas: boolean = this.displayOrder.indexOf(LibraryView.NAS) >= 0;

    if (displayHasNas && !hasNas) {
      if (!this.nasHiding) {
        this.startNasDisappear();
      }
      return;
    }
    if (hasNas) {
      if (this.nasHiding || !displayHasNas) {
        this.startNasAppear(next);
      } else {
        this.displayOrder = next;
      }
      return;
    }
    if (!this.nasHiding) {
      this.displayOrder = next;
    }
  }

  private beginReorder(): void {
    if (this.disabled) {
      return;
    }
    this.resetTabAnimation();
    this.reordering = true;
    this.suppressClick = true;
    if (this.suppressClickTimer >= 0) {
      clearTimeout(this.suppressClickTimer);
    }
    // 只有长按但没有拖动时，避免 reordering/suppressClick 永久生效。
    this.suppressClickTimer = setTimeout(() => {
      this.suppressClickTimer = -1;
      this.suppressClick = false;
      this.reordering = false;
    }, TAB_REORDER_IDLE_RESET_MS);
  }

  private moveTab(from: number, to: number): void {
    if (this.disabled) {
      return;
    }
    if (from < 0 || from >= this.displayOrder.length ||
      to < 0 || to >= this.displayOrder.length || from === to) {
      return;
    }
    const next: number[] = this.displayOrder.slice();
    const moved: number = next[from];
    next.splice(from, 1);
    next.splice(to, 0, moved);
    this.displayOrder = next;
    this.onReorder(next.slice());
  }

  private endReorder(): void {
    if (this.disabled) {
      return;
    }
    this.reordering = false;
    this.suppressClick = true;
    if (this.suppressClickTimer >= 0) {
      clearTimeout(this.suppressClickTimer);
    }
    this.suppressClickTimer = setTimeout(() => {
      this.suppressClickTimer = -1;
      this.suppressClick = false;
    }, TAB_REORDER_CLICK_GUARD_MS);
  }

  @Builder
  TabLabel(mode: number) {
    Stack({ alignContent: Alignment.Center }) {
      // 与前景文字同尺寸的透明文字层，仅作为绿色高亮底随 opacity 淡入淡出。
      Text(I18n.t(VIEW_TABS[mode]))
        .fontSize(Theme.F_TAB)
        .fontWeight(this.viewMode === mode ? FontWeight.Medium : FontWeight.Normal)
        .maxLines(1)
        .fontColor(Color.Transparent)
        .padding({
          left: TAB_ITEM_HORIZONTAL_PADDING,
          right: TAB_ITEM_HORIZONTAL_PADDING,
          top: TAB_ITEM_VERTICAL_PADDING,
          bottom: TAB_ITEM_VERTICAL_PADDING
        })
        .borderRadius(Theme.R_FULL)
        .backgroundColor(Theme.ACCENT)
        .opacity(this.viewMode === mode ? 1 : 0)
        .animation({ duration: TAB_HIGHLIGHT_ANIM_MS, curve: Theme.EASE })
        .hitTestBehavior(HitTestMode.None)
        .accessibilityLevel('no')

      Text(I18n.t(VIEW_TABS[mode]))
        .fontSize(Theme.F_TAB)
        .fontWeight(this.viewMode === mode ? FontWeight.Medium : FontWeight.Normal)
        .maxLines(1)
        .fontColor(this.viewMode === mode ? Theme.ON_ACCENT : Theme.TEXT_1)
        .animation({ duration: TAB_HIGHLIGHT_ANIM_MS, curve: Theme.EASE })
        .textShadow({
          radius: Theme.TEXT_SHADOW_RADIUS,
          color: Theme.TEXT_SHADOW,
          offsetX: 0,
          offsetY: Theme.TEXT_SHADOW_OFFSET_Y
        })
        .padding({
          left: TAB_ITEM_HORIZONTAL_PADDING,
          right: TAB_ITEM_HORIZONTAL_PADDING,
          top: TAB_ITEM_VERTICAL_PADDING,
          bottom: TAB_ITEM_VERTICAL_PADDING
        })
        .accessibilityLevel('no')
    }
    .borderRadius(Theme.R_FULL)
    .backgroundColor(Theme.CONTROL_BG)
    .border({
      width: this.viewMode === mode || Theme.isDark ? 0 : Theme.HAIRLINE_WIDTH,
      color: Theme.CONTROL_BORDER,
      radius: Theme.R_FULL
    })
    .animation({ duration: TAB_HIGHLIGHT_ANIM_MS, curve: Theme.EASE })
    .accessibilityGroup(true)
    .accessibilityText(I18n.t(VIEW_TABS[mode]))
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityStateDescription(this.viewMode === mode
      ? I18n.t('selected_a11y')
      : I18n.t('not_selected_a11y'))
    .accessibilityLevel('yes')
    .scale({
      x: this.animatingMode === mode ? this.tabScale : 1,
      y: this.animatingMode === mode ? this.tabScale : 1
    })
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.tabDown(mode);
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.tabUp(mode);
      }
    })
    .onClick(() => {
      if (!this.suppressClick && !this.reordering && !this.disabled &&
        !(mode === LibraryView.NAS && !this.nasTargetVisible)) {
        this.onSelect(mode);
      }
    })
  }

  build() {
    Stack() {
      List({ space: 0, scroller: this.scroller }) {
        ForEach(this.displayOrder, (mode: number) => {
          // 每个条目必须是单个 ListItem 根节点，ForEach.onMove 才会接管长按拖拽。
          // 模式差异只能放在 ListItem 内部，放到外层 if/else 会得到 IfElse 根节点导致拖拽失效。
          ListItem() {
            if (mode === LibraryView.NAS) {
              Row() {
                this.TabLabel(mode)
              }
              .width(this.nasTabWidth)
              .height('100%')
              .clip(true)
              .constraintSize({ minWidth: 0 })
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
            } else {
              this.TabLabel(mode)
            }
          }
          .margin({
            left: mode === LibraryView.NAS ? this.nasItemMargin : TAB_ITEM_HORIZONTAL_MARGIN,
            right: mode === LibraryView.NAS ? this.nasItemMargin : TAB_ITEM_HORIZONTAL_MARGIN
          })
        }, (mode: number) => `${mode}-${this.languageVersion}`)
          .onMove((from: number, to: number) => {
            this.moveTab(from, to);
            this.endReorder();
          }, {
            onLongPress: (index: number) => {
              this.beginReorder();
            },
            onDragStart: (index: number) => {
              this.beginReorder();
            },
            onDrop: (index: number) => {
              this.endReorder();
            }
          })
      }
      .listDirection(Axis.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .height('100%')
      .enabled(!this.disabled)

      Row() {
        Column()
          .width(VIEW_TAB_FADE_WIDTH)
          .height('100%')
          .linearGradient({
            angle: 90,
            colors: [[Color.Black, 0.0], [Theme.TRANSPARENT, 1.0]]
          })
          .blendMode(BlendMode.DST_OUT, BlendApplyType.OFFSCREEN)

        Column()
          .width(VIEW_TAB_FADE_WIDTH)
          .height('100%')
          .linearGradient({
            angle: 90,
            colors: [[Theme.TRANSPARENT, 0.0], [Color.Black, 1.0]]
          })
          .blendMode(BlendMode.DST_OUT, BlendApplyType.OFFSCREEN)
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.SpaceBetween)
      .hitTestBehavior(HitTestMode.None)
    }
    .width('100%')
    .height(this.tabBarHeight)
    .margin({ top: TAB_BAR_TOP_MARGIN })
    .opacity(this.disabled ? DISABLED_ACTION_OPACITY : 1)
    .animation({ duration: Theme.D_DISABLED, curve: Theme.EASE })
    .renderGroup(true)
  }
}
