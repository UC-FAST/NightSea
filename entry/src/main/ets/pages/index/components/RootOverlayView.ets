import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { CoverArt } from '../../../components/CoverArt';
import { beginCoverShareDrag } from '../../../common/CoverDrag';
import { preloadCoverForVp } from '../../../common/CoverPreload';
import { CoverSwipeTarget } from '../../../model/CoverSwipeTarget';
import {
  clampSwipeOffset, PLAYER_COVER_SWIPE_COMMIT_RATIO, resolveSwipeStep, swipeDirectionFor
} from '../../../common/SwipeCommitRules';
import {
  PLAYER_DISMISS_SWIPE_START_DISTANCE_VP, resolvePlayerDismissSwipe
} from '../../../common/PlayerDismissRules';

/** 封面跟手切歌：手势启动距离、提交/回弹动画时长与提交兜底恢复时长。 */
const COVER_SWIPE_START_DISTANCE_VP: number = 16;
const COVER_SWIPE_ANIM_MS: number = 180;
const COVER_SWIPE_COMMIT_FALLBACK_MS: number = 500;

@ComponentV2
export struct RootOverlayView {
  @Param pageIndex: number = 0;
  /** 宽屏分栏：播放页与歌词页同屏时整张封面保持原有切歌手势。 */
  @Param sideBySide: boolean = false;
  /** 播放页稳定态允许长按封面拖给小艺（由 Index 单点判定，避免与底层 PlayerPage 判定漂移）。 */
  @Param coverDragEnabled: boolean = false;
  @Param morphActive: boolean = false;
  @Param openProgress: number = -1;
  @Param returnProgress: number = -1;
  @Param hasCurrent: boolean = false;
  @Param currentSongId: string = '';
  @Param playerCoverSize: number = 0;
  @Param miniCoverSize: number = 0;
  @Param coverPath: string = '';
  @Param coverDimension: number = 0;
  @Param coverDecodeDimension: number = 0;
  @Param coverRadius: number = 0;
  @Param coverScale: number = 1;
  @Param coverX: number = 0;
  @Param coverY: number = 0;
  @Param coverHiddenOnCompactLyrics: boolean = false;
  /** 封面版本：云端/联网封面落盘后驱动共享封面重建。 */
  @Param coverVersion: number = 0;
  /** 播放页稳定态启用共享封面切歌推拉；其它转场/歌词页关闭。 */
  @Param slideOnPathChange: boolean = false;
  @Param slideDirection: number = 1;
  @Param foregroundSyncSeq: number = 0;
  @Event onCoverClick: () => void = () => {
  };
  /** 跟手切歌时查询当前方向的邻曲预览目标（只读，不改变播放队列）。 */
  @Event onCoverSwipeTarget: (direction: number) => CoverSwipeTarget = () => new CoverSwipeTarget();
  /** 跟手切歌松手达到阈值并滑到满幅后，提交切歌。 */
  @Event onCoverSwipeCommit: (direction: number) => void = () => {
  };
  /** 播放页封面区域下滑：复用播放页收起逻辑。 */
  @Event onCoverSwipeDown: () => void = () => {
  };

  @Local private swipeOffsetX: number = 0;
  @Local private swipeDirection: number = 0;
  @Local private swipePreviewPath: string = '';
  @Local private swipeTargetSongId: string = '';
  @Local private swipeCommitted: boolean = false;
  private swipeDragging: boolean = false;
  private swipeAnimating: boolean = false;
  private swipeSourceSongId: string = '';
  private swipeToken: number = 0;
  private swipeCommitTimer: number = -1;

  aboutToAppear(): void {
    this.preloadCoverSwipeTargets();
  }

  aboutToDisappear(): void {
    this.resetCoverSwipeState();
  }

  /** 当前歌曲/封面路径变化：提交等待期间由 CoverArt 提升后经延迟回调复位；其它情况立即取消跟手状态。 */
  @Monitor('currentSongId', 'coverPath')
  onCoverIdentityChanged(mon?: IMonitor): void {
    if (this.swipeCommitted) {
      return;
    }
    if (this.hasCoverSwipeActivity()) {
      this.resetCoverSwipeState();
    }
    this.preloadCoverSwipeTargets();
  }

  /** 回前台立即同步封面时取消在途跟手切歌状态。 */
  @Monitor('foregroundSyncSeq')
  onForegroundSyncForSwipe(mon?: IMonitor): void {
    if (this.hasCoverSwipeActivity()) {
      this.resetCoverSwipeState();
    }
  }

  /** 离开播放页稳定态（切页、morph/英雄转场、无当前歌曲）时清理跟手切歌状态；进入稳定态或尺寸变化后预热邻曲封面。 */
  @Monitor('pageIndex', 'morphActive', 'openProgress', 'returnProgress', 'hasCurrent', 'coverDecodeDimension')
  onCoverSwipeAvailabilityChanged(mon?: IMonitor): void {
    if (!this.coverSwipeEnabled() && this.hasCoverSwipeActivity()) {
      this.resetCoverSwipeState();
    }
    if (this.coverSwipeEnabled()) {
      this.preloadCoverSwipeTargets();
    }
  }

  /** 播放页点封面进歌词页，歌词页点封面回播放页。 */
  private coverAccessibilityLabel(): string {
    return this.pageIndex === 2 ? I18n.t('open_player_a11y') : I18n.t('open_lyrics_a11y');
  }

  /** 播放页大封面与歌词页顶部小封面在稳定态启用跟手切歌；非分栏播放页下半区触摸透传底层。 */
  private coverSwipeEnabled(): boolean {
    return (this.pageIndex === 1 || this.pageIndex === 2) && !this.morphActive &&
      this.openProgress < 0 && this.returnProgress < 0 && this.hasCurrent;
  }

  /** 竖屏播放页稳定态：下半封面触摸透传给底层 Swiper/PlayerPage。 */
  private lowerCoverPassThrough(): boolean {
    return this.pageIndex === 1 && !this.sideBySide && this.coverSwipeEnabled();
  }

  /** 稳定态竖屏播放页只保留上半封面命中；其他状态保持整张封面。 */
  private coverTouchRegion(): Rectangle {
    if (this.lowerCoverPassThrough()) {
      return { x: 0, y: 0, width: '100%', height: '50%' };
    }
    return { x: 0, y: 0, width: '100%', height: '100%' };
  }

  private hasCoverSwipeActivity(): boolean {
    return this.swipeDragging || this.swipeAnimating || this.swipeCommitted ||
      this.swipeDirection !== 0 || this.swipeOffsetX !== 0 || this.swipePreviewPath.length > 0 ||
      this.swipeTargetSongId.length > 0;
  }

  private coverSwipeSpan(): number {
    return this.coverDimension > 0 ? this.coverDimension : this.playerCoverSize;
  }

  private coverPreloadDecodeVp(): number {
    return this.coverDecodeDimension > 0 ? this.coverDecodeDimension : this.coverDimension;
  }

  /** 提前把前后邻曲封面按共享封面实际解码档位预热进内存缓存，避免跟手预览先显示默认封面。 */
  private preloadCoverSwipeTargets(): void {
    if (!this.coverSwipeEnabled()) {
      return;
    }
    const decodeVp: number = this.coverPreloadDecodeVp();
    if (decodeVp <= 0) {
      return;
    }
    const next: CoverSwipeTarget = this.onCoverSwipeTarget(1);
    preloadCoverForVp(next.coverPath, decodeVp, this.getUIContext());
    const previous: CoverSwipeTarget = this.onCoverSwipeTarget(-1);
    preloadCoverForVp(previous.coverPath, decodeVp, this.getUIContext());
  }

  private clearSwipeTimers(): void {
    if (this.swipeCommitTimer >= 0) {
      clearTimeout(this.swipeCommitTimer);
      this.swipeCommitTimer = -1;
    }
  }

  private resetCoverSwipeState(): void {
    this.swipeToken++;
    this.clearSwipeTimers();
    this.swipeDragging = false;
    this.swipeAnimating = false;
    this.swipeCommitted = false;
    this.swipeSourceSongId = '';
    this.swipeTargetSongId = '';
    this.swipePreviewPath = '';
    this.swipeDirection = 0;
    this.swipeOffsetX = 0;
  }

  private applySwipeDirection(direction: number): void {
    if (direction === 0 || direction === this.swipeDirection) {
      return;
    }
    this.swipeDirection = direction;
    const target: CoverSwipeTarget = this.onCoverSwipeTarget(direction);
    this.swipeTargetSongId = target.songId;
    this.swipePreviewPath = target.coverPath;
  }

  private updateCoverSwipe(offsetX: number): void {
    if (!this.swipeDragging || this.swipeAnimating || this.swipeCommitted) {
      return;
    }
    const next: number = clampSwipeOffset(offsetX, this.coverSwipeSpan());
    this.swipeOffsetX = next;
    this.applySwipeDirection(swipeDirectionFor(next));
  }

  private beginCoverSwipe(offsetX: number): void {
    if (!this.coverSwipeEnabled() || this.swipeAnimating || this.swipeCommitted) {
      return;
    }
    this.preloadCoverSwipeTargets();
    this.clearSwipeTimers();
    this.swipeToken++;
    this.swipeDragging = true;
    this.swipeSourceSongId = this.currentSongId;
    this.swipeDirection = 0;
    this.swipePreviewPath = '';
    this.swipeTargetSongId = '';
    this.swipeOffsetX = 0;
    this.updateCoverSwipe(offsetX);
  }

  private settleCoverSwipe(): void {
    if (this.swipeAnimating) {
      return;
    }
    const token: number = this.swipeToken;
    this.swipeAnimating = true;
    this.getUIContext().animateTo({
      duration: COVER_SWIPE_ANIM_MS,
      curve: Theme.EASE,
      onFinish: () => {
        if (token !== this.swipeToken) {
          return;
        }
        this.resetCoverSwipeState();
      }
    }, () => {
      this.swipeOffsetX = 0;
    });
  }

  private endCoverSwipe(): void {
    if (!this.swipeDragging || this.swipeAnimating || this.swipeCommitted) {
      return;
    }
    this.swipeDragging = false;
    const step: number = resolveSwipeStep(
      this.swipeOffsetX, this.coverSwipeSpan(), PLAYER_COVER_SWIPE_COMMIT_RATIO);
    if (step === 0) {
      this.settleCoverSwipe();
      return;
    }
    this.commitCoverSwipe(step);
  }

  private cancelCoverSwipe(): void {
    if (!this.swipeDragging || this.swipeAnimating || this.swipeCommitted) {
      return;
    }
    this.swipeDragging = false;
    this.settleCoverSwipe();
  }

  private commitCoverSwipe(direction: number): void {
    if (this.swipeAnimating) {
      return;
    }
    const span: number = this.coverSwipeSpan();
    const target: number = direction > 0 ? -span : span;
    const token: number = this.swipeToken;
    this.applySwipeDirection(direction);
    this.swipeAnimating = true;
    this.getUIContext().animateTo({
      duration: COVER_SWIPE_ANIM_MS,
      curve: Theme.EASE,
      onFinish: () => {
        if (token !== this.swipeToken) {
          return;
        }
        this.swipeAnimating = false;
        if (this.currentSongId !== this.swipeSourceSongId) {
          this.resetCoverSwipeState();
          return;
        }
        this.swipeCommitted = true;
        this.swipeCommitTimer = setTimeout(() => {
          this.swipeCommitTimer = -1;
          if (token !== this.swipeToken) {
            return;
          }
          this.recoverUnconsumedSwipe(token);
        }, COVER_SWIPE_COMMIT_FALLBACK_MS);
        this.onCoverSwipeCommit(direction);
      }
    }, () => {
      this.swipeOffsetX = target;
    });
  }

  private recoverUnconsumedSwipe(token: number): void {
    if (token !== this.swipeToken || !this.swipeCommitted) {
      return;
    }
    this.swipeCommitted = false;
    this.swipeAnimating = true;
    this.getUIContext().animateTo({
      duration: COVER_SWIPE_ANIM_MS,
      curve: Theme.EASE,
      onFinish: () => {
        if (token !== this.swipeToken) {
          return;
        }
        this.resetCoverSwipeState();
        this.preloadCoverSwipeTargets();
      }
    }, () => {
      this.swipeOffsetX = 0;
    });
  }

  private handleSwipeCommitConsumed(): void {
    if (!this.swipeCommitted) {
      return;
    }
    this.resetCoverSwipeState();
    this.preloadCoverSwipeTargets();
  }

  private startCoverDrag(event: DragEvent): DragItemInfo {
    this.resetCoverSwipeState();
    return beginCoverShareDrag(event, this.coverPath, this.getUIContext());
  }

  /** 共享封面是否需要绘制（播放页/歌词页稳定态或转场中）。 */
  private coverShown(): boolean {
    return this.hasCurrent &&
      (this.playerCoverSize > 0 || (this.openProgress >= 0 && this.miniCoverSize > 0)) &&
      (this.pageIndex > 0 || this.returnProgress >= 0 || this.openProgress >= 0);
  }

  /** 共享封面当前是否应显示（外屏短屏歌词页稳定态隐藏）。 */
  private coverLayerVisible(): boolean {
    return !this.coverHiddenOnCompactLyrics &&
      (this.pageIndex >= 1 || this.morphActive || this.openProgress >= 0 ||
      this.returnProgress >= 0);
  }

  build() {
    Stack() {
      if (this.coverShown()) {
        CoverArt({
          path: this.coverPath,
          dimension: this.coverDimension,
          decodeDimension: this.coverDecodeDimension,
          radius: 0,
          showBorder: false,
          contentScale: this.coverScale,
          contentScaleAnimMs: Theme.D_TRANSITION,
          fillParent: true,
          version: this.coverVersion,
          slideOnPathChange: this.slideOnPathChange,
          slideDirection: this.slideDirection,
          foregroundSyncSeq: this.foregroundSyncSeq,
          currentSongId: this.currentSongId,
          swipeOffsetX: this.swipeOffsetX,
          swipeDirection: this.swipeDirection,
          swipePreviewPath: this.swipePreviewPath,
          swipeCommitted: this.swipeCommitted,
          swipeTargetSongId: this.swipeTargetSongId,
          onSwipeCommitConsumed: () => {
            this.handleSwipeCommitConsumed();
          }
        })
      }
    }
    .width(this.coverShown() ? this.coverDimension : 0)
    .height(this.coverShown() ? this.coverDimension : 0)
    .borderRadius(this.coverRadius)
    .border({
      width: Theme.HAIRLINE_WIDTH,
      color: Theme.STROKE,
      radius: this.coverRadius
    })
    .clip(true)
    .position({ x: this.coverX, y: this.coverY })
    .visibility(this.coverShown() && this.coverLayerVisible() ? Visibility.Visible : Visibility.Hidden)
    .transition(TransitionEffect.IDENTITY)
    .hitTestBehavior(this.coverShown() && this.coverLayerVisible()
      ? (this.coverSwipeEnabled() ? HitTestMode.Block : HitTestMode.Transparent)
      : HitTestMode.None)
    .responseRegion(this.coverTouchRegion())
    .draggable(this.coverDragEnabled)
    .onDragStart((event: DragEvent): DragItemInfo => this.startCoverDrag(event))
    .accessibilityText(this.coverAccessibilityLabel())
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityLevel('yes')
    .onClick(() => {
      this.onCoverClick();
    })
    .gesture(
      GestureGroup(GestureMode.Exclusive,
        PanGesture({ fingers: 1, direction: PanDirection.Horizontal, distance: COVER_SWIPE_START_DISTANCE_VP })
          .onActionStart((event: GestureEvent) => {
            this.beginCoverSwipe(event.offsetX);
          })
          .onActionUpdate((event: GestureEvent) => {
            this.updateCoverSwipe(event.offsetX);
          })
          .onActionEnd(() => {
            this.endCoverSwipe();
          })
          .onActionCancel(() => {
            this.cancelCoverSwipe();
          }),
        PanGesture({ fingers: 1, direction: PanDirection.Down, distance: PLAYER_DISMISS_SWIPE_START_DISTANCE_VP })
          .onActionStart(() => {
            if (this.hasCoverSwipeActivity()) {
              this.resetCoverSwipeState();
            }
          })
          .onActionEnd((event: GestureEvent) => {
            if (this.pageIndex === 1 && this.coverSwipeEnabled() &&
              resolvePlayerDismissSwipe(event.offsetY, event.velocityY)) {
              this.onCoverSwipeDown();
            }
          })
      )
    )
    .zIndex(2)
  }
}
