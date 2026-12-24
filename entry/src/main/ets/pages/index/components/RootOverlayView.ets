import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { CoverArt } from '../../../components/CoverArt';
import { beginCoverShareDrag } from '../../../common/CoverDrag';
import { preloadCoverForVp } from '../../../common/CoverPreload';
import { CoverSwipeTarget } from '../../../model/CoverSwipeTarget';
import {
  CoverSwipeScrubState, PLAYER_COVER_SWIPE_COMMIT_RATIO, resolveCoverSwipeScrub
} from '../../../common/SwipeCommitRules';
import {
  PLAYER_DISMISS_SWIPE_START_DISTANCE_VP, resolvePlayerDismissSwipe
} from '../../../common/PlayerDismissRules';

/** 封面跟手切歌：手势启动距离、提交/回弹动画时长、提交兜底恢复时长与预取邻曲数。 */
const COVER_SWIPE_START_DISTANCE_VP: number = 16;
const COVER_SWIPE_ANIM_MS: number = 180;
const COVER_SWIPE_COMMIT_FALLBACK_MS: number = 500;
const COVER_SWIPE_PRELOAD_STEPS: number = 3;
const COVER_SWIPE_OFFSET_EPSILON: number = 0.01;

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
  /** 跟手切歌时查询相对当前 offset 步的目标（0=当前，+k=后 k 首，-k=前 k 首；只读，不改播放队列）。 */
  @Event onCoverSwipeTarget: (offset: number) => CoverSwipeTarget = () => new CoverSwipeTarget();
  /** 跟手切歌松手后提交切到相对当前 offset 步的目标曲。 */
  @Event onCoverSwipeCommit: (offset: number, targetSongId: string) => void = () => {
  };
  /** 播放页封面区域下滑：复用播放页收起逻辑。 */
  @Event onCoverSwipeDown: () => void = () => {
  };

  @Local private swipeOffsetX: number = 0;
  @Local private swipeDirection: number = 0;
  @Local private swipePreviewPath: string = '';
  @Local private swipeTargetSongId: string = '';
  @Local private swipeBasePath: string = '';
  @Local private swipeBaseSongId: string = '';
  @Local private swipeCommitted: boolean = false;
  private swipeDragging: boolean = false;
  private swipeAnimating: boolean = false;
  private swipeSourceSongId: string = '';
  private swipeToken: number = 0;
  private swipeCommitTimer: number = -1;
  private preloadTimer: number = -1;
  private pendingPreloadOffset: number = 0;
  private swipeRawOffsetX: number = 0;
  private swipePreviewSelected: boolean = false;
  private swipeCommitSteps: number = 0;
  private swipeCommitSongId: string = '';
  private swipeLastPreviewOffset: number = 0;
  private swipeTargets: Map<number, CoverSwipeTarget> = new Map<number, CoverSwipeTarget>();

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
      this.swipeTargetSongId.length > 0 || this.swipeBasePath.length > 0 ||
      this.swipeBaseSongId.length > 0 || this.swipeRawOffsetX !== 0;
  }

  private coverSwipeSpan(): number {
    return this.coverDimension > 0 ? this.coverDimension : this.playerCoverSize;
  }

  private coverPreloadDecodeVp(): number {
    return this.coverDecodeDimension > 0 ? this.coverDecodeDimension : this.coverDimension;
  }

  /** 提前把前后多首邻曲封面按共享封面实际解码档位预热进内存缓存，避免跟手预览先显示默认封面。 */
  private preloadCoverSwipeTargets(): void {
    if (!this.coverSwipeEnabled()) {
      return;
    }
    const decodeVp: number = this.coverPreloadDecodeVp();
    if (decodeVp <= 0) {
      return;
    }
    for (let offset = 1; offset <= COVER_SWIPE_PRELOAD_STEPS; offset++) {
      this.preloadCoverAtOffset(offset);
      this.preloadCoverAtOffset(-offset);
    }
  }

  /** 拖动开始/跨步时紧急预取近邻（可见优先级，可提升已排队的后台请求）。 */
  private preloadCoverSwipeTargetsUrgent(): void {
    if (!this.coverSwipeEnabled()) {
      return;
    }
    const decodeVp: number = this.coverPreloadDecodeVp();
    if (decodeVp <= 0) {
      return;
    }
    for (let offset = 1; offset <= COVER_SWIPE_PRELOAD_STEPS; offset++) {
      this.preloadCoverAtOffset(offset, true);
      this.preloadCoverAtOffset(-offset, true);
    }
  }

  private preloadCoverAtOffset(offset: number, urgent: boolean = false): void {
    if (offset === 0) {
      return;
    }
    const decodeVp: number = this.coverPreloadDecodeVp();
    if (decodeVp <= 0) {
      return;
    }
    const target: CoverSwipeTarget = this.onCoverSwipeTarget(offset);
    if (target.coverPath.length > 0) {
      preloadCoverForVp(target.coverPath, decodeVp, this.getUIContext(), urgent);
    }
  }

  /** 相对当前歌曲 offset 步的目标快照（0=当前曲；每次拖拽会话内缓存，避免重复查询）。 */
  private targetAt(offset: number): CoverSwipeTarget {
    if (offset === 0) {
      const current: CoverSwipeTarget = new CoverSwipeTarget();
      current.songId = this.currentSongId;
      current.coverPath = this.coverPath;
      return current;
    }
    const cached: CoverSwipeTarget | undefined = this.swipeTargets.get(offset);
    if (cached !== undefined) {
      return cached;
    }
    const target: CoverSwipeTarget = this.onCoverSwipeTarget(offset);
    this.swipeTargets.set(offset, target);
    return target;
  }

  private clearSwipeTimers(): void {
    if (this.swipeCommitTimer >= 0) {
      clearTimeout(this.swipeCommitTimer);
      this.swipeCommitTimer = -1;
    }
    if (this.preloadTimer >= 0) {
      clearTimeout(this.preloadTimer);
      this.preloadTimer = -1;
    }
  }

  /** 拖动中预取下一张封面：合并到下一次事件循环，避免逐帧触发解码队列与日志。 */
  private scheduleCoverPreload(offset: number): void {
    this.pendingPreloadOffset = offset;
    if (this.preloadTimer >= 0) {
      return;
    }
    this.preloadTimer = setTimeout(() => {
      this.preloadTimer = -1;
      const first: number = this.pendingPreloadOffset;
      const dir: number = first >= 0 ? 1 : -1;
      this.preloadCoverAtOffset(first, true);
      this.preloadCoverAtOffset(first + dir, true);
    }, 0);
  }

  private resetCoverSwipeState(): void {
    this.swipeToken++;
    this.clearSwipeTimers();
    this.swipeDragging = false;
    this.swipeAnimating = false;
    this.swipeCommitted = false;
    this.swipeSourceSongId = '';
    this.swipeRawOffsetX = 0;
    this.swipeTargets.clear();
    this.clearSwipeVisualState();
  }

  /** 清空拖动中的基线与预览层状态（不影响拖拽标记/定时器）；先清基线 songId 再清 path。 */
  private clearSwipeVisualState(): void {
    if (this.swipeBaseSongId.length > 0) {
      this.swipeBaseSongId = '';
    }
    if (this.swipeBasePath.length > 0) {
      this.swipeBasePath = '';
    }
    if (this.swipeTargetSongId.length > 0) {
      this.swipeTargetSongId = '';
    }
    if (this.swipePreviewPath.length > 0) {
      this.swipePreviewPath = '';
    }
    if (this.swipeDirection !== 0) {
      this.swipeDirection = 0;
    }
    if (this.swipeOffsetX !== 0) {
      this.swipeOffsetX = 0;
    }
    this.swipePreviewSelected = false;
    this.swipeCommitSteps = 0;
    this.swipeCommitSongId = '';
    this.swipeLastPreviewOffset = 0;
  }

  /**
   * 按 1:1 循环步进结果更新基线/预览目标：
   * 每越过一整张封面宽度，基线切到刚滑过的那首（上一张预览无缝变基线），预览换到下一首。
   * 若下一首不存在或与基线相同（顺序边界/单曲），冻结在已越过的最后一首，避免露出空白占位。
   */
  private applySwipeScrubState(state: CoverSwipeScrubState): void {
    if (state.direction === 0) {
      this.clearSwipeVisualState();
      return;
    }
    const direction: number = state.direction;
    const baseOffset: number = direction * state.passedSteps;
    const previewOffset: number = direction * (state.passedSteps + 1);
    const baseTarget: CoverSwipeTarget = this.targetAt(baseOffset);
    if (baseTarget.songId.length === 0) {
      this.freezeSwipeAt(0, direction);
      return;
    }
    const previewTarget: CoverSwipeTarget = this.targetAt(previewOffset);
    const previewValid: boolean = previewTarget.songId.length > 0 &&
      previewTarget.songId !== baseTarget.songId;
    if (!previewValid) {
      this.freezeSwipeAt(state.passedSteps, direction);
      return;
    }
    const nextBaseSongId: string = state.passedSteps > 0 ? baseTarget.songId : '';
    const nextBasePath: string = state.passedSteps > 0 ? baseTarget.coverPath : '';
    // 先写基线/预览目标，最后写方向与位移：即使参数分批生效也不会先出现“位移归零但基线未切”的旧图帧。
    if (this.swipeBaseSongId !== nextBaseSongId) {
      this.swipeBaseSongId = nextBaseSongId;
    }
    if (this.swipeBasePath !== nextBasePath) {
      this.swipeBasePath = nextBasePath;
    }
    if (this.swipePreviewPath !== previewTarget.coverPath) {
      this.swipePreviewPath = previewTarget.coverPath;
    }
    if (this.swipeTargetSongId !== previewTarget.songId) {
      this.swipeTargetSongId = previewTarget.songId;
    }
    if (this.swipeDirection !== direction) {
      this.swipeDirection = direction;
    }
    if (this.swipeOffsetX !== state.visualOffsetX) {
      this.swipeOffsetX = state.visualOffsetX;
    }
    this.swipePreviewSelected = state.previewSelected;
    this.swipeCommitSteps = state.commitSteps;
    this.swipeCommitSongId = state.previewSelected ? previewTarget.songId : baseTarget.songId;
    if (this.swipeLastPreviewOffset !== previewOffset) {
      this.swipeLastPreviewOffset = previewOffset;
      this.scheduleCoverPreload(previewOffset + direction);
    }
  }

  /** 无法继续前进/后退时冻结在已越过的最后一首（passedSteps=0 时画面完全不动）。 */
  private freezeSwipeAt(passedSteps: number, direction: number): void {
    this.swipePreviewSelected = false;
    if (passedSteps <= 0) {
      this.swipeOffsetX = 0;
      this.clearSwipeVisualState();
      return;
    }
    const baseTarget: CoverSwipeTarget = this.targetAt(direction * passedSteps);
    if (baseTarget.songId.length === 0) {
      this.swipeOffsetX = 0;
      this.clearSwipeVisualState();
      return;
    }
    this.swipeBaseSongId = baseTarget.songId;
    this.swipeBasePath = baseTarget.coverPath;
    this.swipeTargetSongId = '';
    this.swipePreviewPath = '';
    this.swipeDirection = direction;
    this.swipeOffsetX = 0;
    this.swipeCommitSteps = direction * passedSteps;
    this.swipeCommitSongId = baseTarget.songId;
    this.swipeLastPreviewOffset = direction * passedSteps;
  }

  private updateCoverSwipe(offsetX: number): void {
    if (!this.swipeDragging || this.swipeAnimating || this.swipeCommitted) {
      return;
    }
    this.swipeRawOffsetX = offsetX;
    const state: CoverSwipeScrubState = resolveCoverSwipeScrub(
      offsetX, this.coverSwipeSpan(), PLAYER_COVER_SWIPE_COMMIT_RATIO);
    this.applySwipeScrubState(state);
  }

  private beginCoverSwipe(offsetX: number): void {
    if (!this.coverSwipeEnabled() || this.swipeAnimating || this.swipeCommitted) {
      return;
    }
    this.preloadCoverSwipeTargetsUrgent();
    this.clearSwipeTimers();
    this.swipeToken++;
    this.swipeDragging = true;
    this.swipeSourceSongId = this.currentSongId;
    this.swipeRawOffsetX = 0;
    this.swipeTargets.clear();
    this.clearSwipeVisualState();
    this.updateCoverSwipe(offsetX);
  }

  private settleCoverSwipe(): void {
    if (this.swipeAnimating) {
      return;
    }
    if (Math.abs(this.swipeOffsetX) <= COVER_SWIPE_OFFSET_EPSILON) {
      this.resetCoverSwipeState();
      this.preloadCoverSwipeTargets();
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
    // 按最终原始位移重算一次，确保提交目标与松手瞬间状态一致（含边界冻结）。
    const state: CoverSwipeScrubState = resolveCoverSwipeScrub(
      this.swipeRawOffsetX, this.coverSwipeSpan(), PLAYER_COVER_SWIPE_COMMIT_RATIO);
    if (state.direction === 0 || state.commitSteps === 0) {
      this.settleCoverSwipe();
      return;
    }
    this.applySwipeScrubState(state);
    const commitSteps: number = this.swipeCommitSteps;
    const commitSongId: string = this.swipeCommitSongId;
    if (commitSteps === 0 || commitSongId.length === 0) {
      this.settleCoverSwipe();
      return;
    }
    if (this.swipePreviewSelected) {
      this.commitPreviewCoverSwipe(commitSteps, commitSongId);
      return;
    }
    this.commitBaseCoverSwipe(commitSteps, commitSongId);
  }

  private cancelCoverSwipe(): void {
    if (!this.swipeDragging || this.swipeAnimating || this.swipeCommitted) {
      return;
    }
    this.swipeDragging = false;
    this.settleCoverSwipe();
  }

  /** 提交预览层：继续把封面滑到满幅（预览层到 0），随后切到预览目标曲。 */
  private commitPreviewCoverSwipe(offsetSteps: number, targetSongId: string): void {
    if (this.swipeAnimating) {
      return;
    }
    const span: number = this.coverSwipeSpan();
    const target: number = offsetSteps > 0 ? -span : span;
    const token: number = this.swipeToken;
    this.swipeAnimating = true;
    this.getUIContext().animateTo({
      duration: COVER_SWIPE_ANIM_MS,
      curve: Theme.EASE,
      onFinish: () => {
        if (token !== this.swipeToken) {
          return;
        }
        this.swipeAnimating = false;
        this.finishCommitCoverSwipe(token, offsetSteps, targetSongId);
      }
    }, () => {
      this.swipeOffsetX = target;
    });
  }

  /** 提交基线层：把余量动画回中（基线层到 0），随后切到已越过的基线目标曲（可跨多首）。 */
  private commitBaseCoverSwipe(offsetSteps: number, targetSongId: string): void {
    if (this.swipeAnimating) {
      return;
    }
    const token: number = this.swipeToken;
    if (Math.abs(this.swipeOffsetX) <= COVER_SWIPE_OFFSET_EPSILON) {
      this.swipeOffsetX = 0;
      this.finishCommitCoverSwipe(token, offsetSteps, targetSongId);
      return;
    }
    this.swipeAnimating = true;
    this.getUIContext().animateTo({
      duration: COVER_SWIPE_ANIM_MS,
      curve: Theme.EASE,
      onFinish: () => {
        if (token !== this.swipeToken) {
          return;
        }
        this.swipeAnimating = false;
        this.finishCommitCoverSwipe(token, offsetSteps, targetSongId);
      }
    }, () => {
      this.swipeOffsetX = 0;
    });
  }

  private finishCommitCoverSwipe(token: number, offsetSteps: number, targetSongId: string): void {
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
    this.onCoverSwipeCommit(offsetSteps, targetSongId);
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
          swipeBasePath: this.swipeBasePath,
          swipeBaseSongId: this.swipeBaseSongId,
          swipeCommitted: this.swipeCommitted,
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
