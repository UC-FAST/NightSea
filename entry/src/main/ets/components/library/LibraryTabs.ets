import { I18n } from '../../common/I18n';
import { TAB_REORDER_CLICK_GUARD_MS, TAB_REORDER_IDLE_RESET_MS } from '../../common/Timing';
import { Theme } from '../../common/Theme';
import { VIEW_TABS } from '../../common/library/LibraryTypes';
import {
  DISABLED_ACTION_OPACITY, HEADER_CONTROL_SIZE,
  TAB_BAR_TOP_MARGIN, TAB_ITEM_HORIZONTAL_MARGIN, TAB_ITEM_HORIZONTAL_PADDING,
  TAB_ITEM_VERTICAL_PADDING, VIEW_TAB_FADE_WIDTH
} from '../../common/library/LibraryConstants';

const TAB_PRESS_MS: number = 90;
const TAB_RETURN_MS: number = 150;
const TAB_PRESS_SCALE: number = 0.92;

@ComponentV2
export struct LibraryTabs {
  @Param tabOrder: number[] = [];
  @Param viewMode: number = 0;
  @Param languageVersion: number = 0;
  @Param scroller: ListScroller = new ListScroller();
  @Param disabled: boolean = false;
  @Event onSelect: (mode: number) => void = () => {};
  @Event onReorder: (order: number[]) => void = () => {};
  @Local private displayOrder: number[] = [];
  @Local private reordering: boolean = false;
  @Local private animatingMode: number = -1;
  @Local private tabScale: number = 1;
  private tabAnimToken: number = 0;
  private suppressClick: boolean = false;
  private suppressClickTimer: number = -1;

  aboutToAppear(): void {
    this.displayOrder = this.tabOrder.slice();
  }

  aboutToDisappear(): void {
    this.tabAnimToken++;
    if (this.suppressClickTimer >= 0) {
      clearTimeout(this.suppressClickTimer);
      this.suppressClickTimer = -1;
    }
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

  @Monitor('tabOrder')
  onTabOrderChanged(mon?: IMonitor): void {
    if (!this.reordering) {
      this.displayOrder = this.tabOrder.slice();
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

  build() {
    Stack() {
      List({ space: 0, scroller: this.scroller }) {
        ForEach(this.displayOrder, (mode: number) => {
          ListItem() {
            Text(I18n.t(VIEW_TABS[mode]))
              .fontSize(Theme.F_TAB)
              .fontWeight(this.viewMode === mode ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.viewMode === mode ? Theme.ON_ACCENT : Theme.TEXT_1)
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
              .borderRadius(Theme.R_FULL)
              .backgroundColor(this.viewMode === mode ? Theme.ACCENT : Theme.CONTROL_BG)
              .border({
                width: this.viewMode === mode || Theme.isDark ? 0 : Theme.HAIRLINE_WIDTH,
                color: Theme.CONTROL_BORDER,
                radius: Theme.R_FULL
              })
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
                if (!this.suppressClick && !this.reordering && !this.disabled) {
                  this.onSelect(mode);
                }
              })
          }
          .margin({ left: TAB_ITEM_HORIZONTAL_MARGIN, right: TAB_ITEM_HORIZONTAL_MARGIN })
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
    .height(HEADER_CONTROL_SIZE)
    .margin({ top: TAB_BAR_TOP_MARGIN })
    .opacity(this.disabled ? DISABLED_ACTION_OPACITY : 1)
    .renderGroup(true)
  }
}
