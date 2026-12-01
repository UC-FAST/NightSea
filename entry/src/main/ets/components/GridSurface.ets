import { LengthMetrics } from '@kit.ArkUI';
import { Theme } from '../common/Theme';
import { SURFACE_FADE_LENGTH } from '../common/LayoutConstants';
import { LAYOUT_RESTORE_DELAY_MS } from '../common/Timing';

/** 保留一个正常的下拉刷新阈值，避免零高度提示导致轻拉即刷新。 */
const REFRESH_TRIGGER_OFFSET: number = 64;
const PADDING_OFFSET_COMMIT_MS: number = 16;

/** 统一网格容器：下拉刷新、内边距、底部留白与滚动索引。 */
@ComponentV2
export struct GridSurface {
  @Param scroller: Scroller = new Scroller();
  @Param pullToRefresh: boolean = false;
  @Param paddingLeft: number = Theme.PAGE_PADDING;
  @Param paddingRight: number = Theme.PAGE_PADDING;
  @Param paddingTop: number = 0;
  @Param paddingAnimationMs: number = 0;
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
  @Local private paddingLeftValue: number = Theme.PAGE_PADDING;
  @Local private paddingRightValue: number = Theme.PAGE_PADDING;
  @Local private offsetX: number = 0;
  private restored: boolean = false;
  /** 冷启动首次布局：把 contentStartOffset 的顶部间距真正滚出来。 */
  private initialStartApplied: boolean = false;
  /** 布局切换后待应用的目标索引；由下一次 onScrollIndex 或兜底定时器消费。 */
  private pendingLayoutRestore: number = -1;
  private layoutRestoreTimer: number = -1;
  private offsetTimer: number = -1;

  @Builder
  EmptyContent() {
  }

  aboutToAppear(): void {
    this.paddingLeftValue = this.paddingLeft;
    this.paddingRightValue = this.paddingRight;
    this.offsetX = 0;
  }

  aboutToDisappear(): void {
    this.clearOffsetTimer();
    if (this.layoutRestoreTimer >= 0) {
      clearTimeout(this.layoutRestoreTimer);
      this.layoutRestoreTimer = -1;
    }
  }

  private clearOffsetTimer(): void {
    if (this.offsetTimer >= 0) {
      clearTimeout(this.offsetTimer);
      this.offsetTimer = -1;
    }
  }

  @Monitor('paddingLeft')
  onPaddingLeftChanged(): void {
    if (this.paddingAnimationMs <= 0) {
      this.paddingLeftValue = this.paddingLeft;
      this.paddingRightValue = this.paddingRight;
      this.offsetX = 0;
      this.clearOffsetTimer();
      return;
    }
    const delta: number = this.paddingLeft - this.paddingLeftValue;
    this.paddingLeftValue = this.paddingLeft;
    this.paddingRightValue = this.paddingRight;
    if (Math.abs(delta) < 0.5) {
      return;
    }
    this.offsetX = -delta;
    this.clearOffsetTimer();
    this.offsetTimer = setTimeout(() => {
      this.offsetTimer = -1;
      this.getUIContext().animateTo({
        duration: this.paddingAnimationMs,
        curve: Theme.EASE
      }, () => {
        this.offsetX = 0;
      });
    }, PADDING_OFFSET_COMMIT_MS);
  }

  @Monitor('paddingRight')
  onPaddingRightChanged(): void {
    this.paddingRightValue = this.paddingRight;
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
    } catch (err) { // silent-ok: 列表尚未布局时滚动定位失败可忽略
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
      } catch (err) { // silent-ok: 首帧滚到顶部失败时保持默认位置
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
      .padding({ left: this.paddingLeftValue, right: this.paddingRightValue, top: this.paddingTop })
      .translate({ x: this.offsetX })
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
              } catch (err) { // silent-ok: 恢复位置失败时停在当前可见区域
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
