import { LengthMetrics } from '@kit.ArkUI';
import { Theme } from '../common/Theme';
import { SURFACE_FADE_LENGTH } from '../common/LayoutConstants';
import { LAYOUT_RESTORE_DELAY_MS } from '../common/Timing';

/** 保留一个正常的下拉刷新阈值，避免零高度提示导致轻拉即刷新。 */
const REFRESH_TRIGGER_OFFSET: number = 64;

/** 统一网格容器：下拉刷新、内边距、底部留白与滚动索引。 */
@ComponentV2
export struct GridSurface {
  @Param scroller: Scroller = new Scroller();
  @Param pullToRefresh: boolean = false;
  @Param paddingLeft: number = Theme.PAGE_PADDING;
  @Param paddingRight: number = Theme.PAGE_PADDING;
  @Param paddingTop: number = 0;
  @Param columnsTemplate: string = '1fr';
  @Param columnsGap: number = 12;
  @Param rowsGap: number = 0;
  @Param cachedCount: number = 4;
  @Param contentEndOffset: number = 0;
  /** 顶部滚动内边距：内容初始位于页头下方，滚动时可穿过页头。 */
  @Param contentStartOffset: number = 0;
  @Param edgeEffectMode: EdgeEffect = EdgeEffect.Spring;
  /** 首次挂载时要恢复的首个可见项索引；0 表示从顶部开始。 */
  @Param restoreIndex: number = 0;
  /** 布局模式版本；变化时按切换前保存的首个可见项重新定位。 */
  @Param layoutVersion: number = 0;
  @Param refreshing: boolean = false;
  @Event onRefresh: () => void = () => {
  };
  @Event onScrollIndex: (first: number, last: number) => void = () => {
  };
  @Event onScrollStart: () => void = () => {
  };
  @Event onScrollStop: () => void = () => {
  };
  @BuilderParam content: () => void = this.EmptyContent;
  private restored: boolean = false;
  /** 冷启动首次布局：把 contentStartOffset 的顶部间距真正滚出来。 */
  private initialStartApplied: boolean = false;
  /** 布局切换后待应用的目标索引；由下一次 onScrollIndex 或兜底定时器消费。 */
  private pendingLayoutRestore: number = -1;
  private layoutRestoreTimer: number = -1;

  @Builder
  EmptyContent() {
  }

  aboutToDisappear(): void {
    if (this.layoutRestoreTimer >= 0) {
      clearTimeout(this.layoutRestoreTimer);
      this.layoutRestoreTimer = -1;
    }
  }

  /** 布局切换后记录目标索引；等 Grid 完成新列布局后再定位，避免按旧布局计算。 */
  @Monitor('layoutVersion')
  onLayoutVersionChanged(mon?: IMonitor): void {
    const target: number = this.restoreIndex;
    if (target <= 0) {
      return;
    }
    this.restored = true;
    this.pendingLayoutRestore = target;
    if (this.layoutRestoreTimer >= 0) {
      clearTimeout(this.layoutRestoreTimer);
    }
    this.layoutRestoreTimer = setTimeout(() => {
      this.layoutRestoreTimer = -1;
      this.applyPendingLayoutRestore();
    }, LAYOUT_RESTORE_DELAY_MS);
  }

  private applyPendingLayoutRestore(): void {
    const target: number = this.pendingLayoutRestore;
    if (target < 0) {
      return;
    }
    this.pendingLayoutRestore = -1;
    try {
      this.scroller.scrollToIndex(target, false, ScrollAlign.START);
    } catch (err) {
    }
  }

  private applyInitialContentStart(): void {
    if (this.initialStartApplied || this.contentStartOffset <= 0 || this.restoreIndex > 0) {
      return;
    }
    this.initialStartApplied = true;
    setTimeout(() => {
      try {
        this.scroller.scrollEdge(Edge.Top);
      } catch (err) {
      }
    }, 0);
  }

  @Builder
  RefreshHint() {
    Row()
      .width('100%')
      .height(0)
  }

  build() {
    Refresh({ refreshing: this.refreshing, builder: this.RefreshHint() }) {
      Grid(this.scroller) {
        this.content()
      }
      .columnsTemplate(this.columnsTemplate)
      .columnsGap(this.columnsGap)
      .rowsGap(this.rowsGap)
      .cachedCount(this.cachedCount)
      .width('100%')
      .height('100%')
      .padding({ left: this.paddingLeft, right: this.paddingRight, top: this.paddingTop })
      .contentStartOffset(this.contentStartOffset)
      .contentEndOffset(this.contentEndOffset)
      .scrollBar(BarState.Off)
      .edgeEffect(this.edgeEffectMode)
      .fadingEdge(true, { fadingEdgeLength: LengthMetrics.vp(SURFACE_FADE_LENGTH) })
      .onScrollIndex((first: number, last: number) => {
        if (this.pendingLayoutRestore >= 0) {
          this.applyPendingLayoutRestore();
          return;
        }
        if (!this.restored) {
          this.restored = true;
          if (this.restoreIndex > 0) {
            const target: number = this.restoreIndex;
            setTimeout(() => {
              try {
                this.scroller.scrollToIndex(target, false, ScrollAlign.START);
              } catch (err) {
              }
            }, 0);
            return;
          }
          this.applyInitialContentStart();
        }
        this.onScrollIndex(first, last);
      })
      .onScrollStart(() => {
        this.onScrollStart();
      })
      .onScrollStop(() => {
        this.onScrollStop();
      })
    }
    .width('100%')
    .height('100%')
    .pullToRefresh(this.pullToRefresh)
    .refreshOffset(REFRESH_TRIGGER_OFFSET)
    .onRefreshing(() => {
      this.onRefresh();
    })
  }
}
