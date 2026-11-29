import { I18n } from '../../common/I18n';
import { TAB_REORDER_CLICK_GUARD_MS, TAB_REORDER_IDLE_RESET_MS } from '../../common/Timing';
import { Theme } from '../../common/Theme';
import { VIEW_TABS } from '../../common/library/LibraryTypes';
import {
  HEADER_CONTROL_SIZE,
  TAB_BAR_TOP_MARGIN, TAB_ITEM_HORIZONTAL_MARGIN, TAB_ITEM_HORIZONTAL_PADDING,
  TAB_ITEM_VERTICAL_PADDING, VIEW_TAB_FADE_WIDTH
} from '../../common/library/LibraryConstants';

@Component
export struct LibraryTabs {
  @Prop @Watch('onTabOrderChanged') tabOrder: number[] = [];
  @Prop viewMode: number = 0;
  @Prop languageVersion: number = 0;
  scroller: ListScroller = new ListScroller();
  onSelect: (mode: number) => void = () => {};
  onReorder: (order: number[]) => void = () => {};
  @State private displayOrder: number[] = [];
  @State private reordering: boolean = false;
  private suppressClick: boolean = false;
  private suppressClickTimer: number = -1;

  aboutToAppear(): void {
    this.displayOrder = this.tabOrder.slice();
  }

  aboutToDisappear(): void {
    if (this.suppressClickTimer >= 0) {
      clearTimeout(this.suppressClickTimer);
      this.suppressClickTimer = -1;
    }
  }

  private onTabOrderChanged(): void {
    if (!this.reordering) {
      this.displayOrder = this.tabOrder.slice();
    }
  }

  private beginReorder(): void {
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
              .fontColor(Theme.ON_ACCENT)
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
              .backgroundColor(this.viewMode === mode ? Theme.ACCENT : Theme.WHITE_05)
              .onClick(() => {
                if (!this.suppressClick && !this.reordering) {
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
    .renderGroup(true)
  }
}
