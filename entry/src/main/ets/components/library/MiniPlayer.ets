import { Theme } from '../../common/Theme';
import { VisualLevel } from '../../common/VisualLevel';
import {
  CoverSwipeScrubState, resolveCoverSwipeScrub, SWIPE_COMMIT_RATIO,
  swipeCommitThreshold
} from '../../common/SwipeCommitRules';
import { preloadCoverForVp } from '../../common/CoverPreload';
import { I18n } from '../../common/I18n';
import { Song } from '../../model/Song';
import { CoverSwipeTarget } from '../../model/CoverSwipeTarget';
import { PlayerViewModel } from '../../viewmodel/PlayerViewModel';
import { coverSlideState } from '../../viewmodel/CoverSlideState';
import { CoverArt } from '../CoverArt';
import { MiniProgressRing } from './MiniProgressRing';
import { MiniPlayerNowText } from './MiniPlayerNowText';
import { PlayCircle } from '../PlayCircle';
import { TapButton } from '../TapButton';
import { HEADER_ACTION_ICON_SIZE } from '../../common/LayoutConstants';
import { isMiniPlayerTextWide } from '../../common/library/MiniPlayerWideRules';
import {
  COVER_PROGRESS_RING_STROKE, MINI_PLAYER_HORIZONTAL_GAP, MINI_PLAYER_TRAILING_GAP,
  MINI_PLAYER_VERTICAL_PADDING, PLAYER_GLASS_BRIGHTNESS, PLAYER_GLASS_SATURATION
} from '../../common/library/LibraryConstants';
const SWIPE_FALLBACK_THRESHOLD: number = 60;
const SWIPE_ANIM_MS: number = 180;
const SWIPE_SETTLE_MS: number = 160;
/** 封面跟手切歌：手势启动距离、动画时长与提交兜底恢复时长。 */
const COVER_SWIPE_START_DISTANCE_VP: number = 16;
const COVER_SWIPE_ANIM_MS: number = SWIPE_ANIM_MS;
const COVER_SWIPE_COMMIT_FALLBACK_MS: number = 500;
const COVER_SWIPE_PRELOAD_STEPS: number = 6;
const COVER_SWIPE_URGENT_PRELOAD_STEPS: number = 4;
const COVER_SWIPE_OFFSET_EPSILON: number = 0.01;
const TEXT_LINE_GAP: number = 3;
const NEXT_OPTICAL_GAP: number = 1;
const MARQUEE_EPSILON: number = 0.5;
const SWIPE_EPSILON: number = 0.01;
const MINI_PRESS_MS: number = 90;
const MINI_RETURN_MS: number = 150;
const MINI_PRESS_SCALE: number = 0.9;
const MINI_NEXT_NUDGE_VP: number = 4;

@ComponentV2
export struct MiniPlayer {
  @Require @Param vm: PlayerViewModel;
  @Param title: string = '';
  @Param artist: string = '';
  @Param cover: string = '';
  @Param miniCoverHidden: boolean = false;
  @Param currentSongId: string = '';
  @Local private textWidth: number = 0;
  @Local private swipeOffsetX: number = 0;
  private swipeAnimating: boolean = false;
  @Local private textSwipeSettling: boolean = false;
  @Local private coverSwipeOffsetX: number = 0;
  @Local private coverSwipeDirection: number = 0;
  @Local private coverSwipePreviewPath: string = '';
  @Local private coverSwipeBasePath: string = '';
  @Local private coverSwipeBaseSongId: string = '';
  @Local private coverSwipeCommitted: boolean = false;
  @Local private coverSwipeTargetSongId: string = '';
  private coverSwipeDragging: boolean = false;
  private coverSwipeAnimating: boolean = false;
  private coverSwipeSourceSongId: string = '';
  private coverSwipeToken: number = 0;
  private coverSwipeCommitTimer: number = -1;
  private coverPreloadTimer: number = -1;
  private coverPendingPreloadOffset: number = 0;
  private coverSwipeRawOffsetX: number = 0;
  private coverSwipePreviewSelected: boolean = false;
  private coverSwipeCommitSteps: number = 0;
  private coverSwipeCommitSongId: string = '';
  private coverSwipeLastPreviewOffset: number = 0;
  private coverSwipeTargets: Map<number, CoverSwipeTarget> = new Map<number, CoverSwipeTarget>();
  @Local private playScale: number = 1;
  @Local private nextScale: number = 1;
  @Local private nextShift: number = 0;
  @Local private queueScale: number = 1;
  @Event onOpenPlayer: () => void = () => {};
  @Event onOpenQueue: () => void = () => {};
  @Event onCoverArea: (x: number, y: number, size: number) => void = () => {};

  aboutToAppear(): void {
    this.preloadAdjacentCovers();
  }

  aboutToDisappear(): void {
    this.resetCoverSwipeState();
  }

  private requestNextTrack(): void {
    coverSlideState.arm(1);
    this.vm.nextTrack();
  }

  private requestPreviousTrack(): void {
    coverSlideState.arm(-1);
    this.vm.previousTrack();
  }

  private playDown(): void {
    this.getUIContext().animateTo({
      duration: MINI_PRESS_MS,
      curve: Theme.EASE
    }, () => {
      this.playScale = MINI_PRESS_SCALE;
    });
  }

  private playUp(): void {
    this.getUIContext().animateTo({
      duration: MINI_RETURN_MS,
      curve: Theme.EASE
    }, () => {
      this.playScale = 1;
    });
  }

  private nextDown(): void {
    this.getUIContext().animateTo({
      duration: MINI_PRESS_MS,
      curve: Theme.EASE
    }, () => {
      this.nextScale = MINI_PRESS_SCALE;
      this.nextShift = MINI_NEXT_NUDGE_VP;
    });
  }

  private nextUp(): void {
    this.getUIContext().animateTo({
      duration: MINI_RETURN_MS,
      curve: Theme.EASE
    }, () => {
      this.nextScale = 1;
      this.nextShift = 0;
    });
  }

  private queueDown(): void {
    this.getUIContext().animateTo({
      duration: MINI_PRESS_MS,
      curve: Theme.EASE
    }, () => {
      this.queueScale = MINI_PRESS_SCALE;
    });
  }

  private queueUp(): void {
    this.getUIContext().animateTo({
      duration: MINI_RETURN_MS,
      curve: Theme.EASE
    }, () => {
      this.queueScale = 1;
    });
  }

  @Monitor('currentSongId')
  onCurrentSongChanged(mon?: IMonitor): void {
    this.resetSwipe();
    this.preloadAdjacentCovers();
    if (this.coverSwipeCommitted) {
      return;
    }
    if (this.hasCoverSwipeActivity()) {
      this.resetCoverSwipeState();
    }
  }

  /** 回前台立即同步封面时取消在途封面跟手切歌状态。 */
  @Monitor('vm.coverForegroundSyncSeq')
  onCoverForegroundSynced(mon?: IMonitor): void {
    if (this.hasCoverSwipeActivity()) {
      this.resetCoverSwipeState();
    }
  }

  private resetSwipe(): void {
    this.swipeOffsetX = 0;
    this.swipeAnimating = false;
    this.textSwipeSettling = false;
  }

  private hasTextWidth(): boolean {
    return this.textWidth > 0 && !Number.isNaN(this.textWidth);
  }

  private isWideForLyric(): boolean {
    return isMiniPlayerTextWide(this.textWidth);
  }

  private isTrackChangeSwiping(): boolean {
    return Math.abs(this.swipeOffsetX) > SWIPE_EPSILON || this.swipeAnimating || this.textSwipeSettling ||
      this.hasCoverSwipeActivity();
  }

  private updateSwipe(offsetX: number): void {
    if (this.swipeAnimating || this.isCoverSwipeBusy()) {
      return;
    }
    const limit: number = this.hasTextWidth() ? this.textWidth : 10000;
    this.swipeOffsetX = Math.max(-limit, Math.min(limit, offsetX));
  }

  private finishSwipe(): void {
    if (this.swipeAnimating || this.isCoverSwipeBusy()) {
      return;
    }
    const threshold: number = this.hasTextWidth()
      ? swipeCommitThreshold(this.textWidth)
      : SWIPE_FALLBACK_THRESHOLD;
    if (this.swipeOffsetX <= -threshold) {
      this.commitSwipe(1);
      return;
    }
    if (this.swipeOffsetX >= threshold) {
      this.commitSwipe(-1);
      return;
    }
    this.settleSwipe();
  }

  private settleSwipe(): void {
    if (this.swipeAnimating || this.isCoverSwipeBusy()) {
      return;
    }
    this.textSwipeSettling = true;
    this.getUIContext().animateTo({
      duration: SWIPE_SETTLE_MS,
      curve: Theme.EASE,
      onFinish: () => {
        this.textSwipeSettling = false;
      }
    }, () => {
      this.swipeOffsetX = 0;
    });
  }

  private commitSwipe(step: number): void {
    if (this.swipeAnimating || this.isCoverSwipeBusy()) {
      return;
    }
    if (!this.hasTextWidth()) {
      if (step > 0) {
        this.requestNextTrack();
      } else {
        this.requestPreviousTrack();
      }
      this.resetSwipe();
      return;
    }
    this.swipeAnimating = true;
    const sourceSongId: string = this.currentSongId;
    const target: number = step > 0 ? -this.textWidth : this.textWidth;
    this.getUIContext().animateTo({
      duration: SWIPE_ANIM_MS,
      curve: Theme.EASE,
      onFinish: () => {
        if (this.currentSongId !== sourceSongId) {
          this.resetSwipe();
          return;
        }
        if (step > 0) {
          this.requestNextTrack();
        } else {
          this.requestPreviousTrack();
        }
        this.resetSwipe();
      }
    }, () => {
      this.swipeOffsetX = target;
    });
  }

  private coverSwipeSpan(): number {
    return Theme.MINI_COVER;
  }

  private hasCoverSwipeActivity(): boolean {
    return this.coverSwipeDragging || this.coverSwipeAnimating || this.coverSwipeCommitted ||
      this.coverSwipeDirection !== 0 || this.coverSwipeOffsetX !== 0 ||
      this.coverSwipePreviewPath.length > 0 || this.coverSwipeTargetSongId.length > 0 ||
      this.coverSwipeBasePath.length > 0 || this.coverSwipeBaseSongId.length > 0 ||
      this.coverSwipeRawOffsetX !== 0;
  }

  private isCoverSwipeBusy(): boolean {
    return this.coverSwipeDragging || this.coverSwipeAnimating || this.coverSwipeCommitted;
  }

  private clearCoverSwipeTimer(): void {
    if (this.coverSwipeCommitTimer >= 0) {
      clearTimeout(this.coverSwipeCommitTimer);
      this.coverSwipeCommitTimer = -1;
    }
    if (this.coverPreloadTimer >= 0) {
      clearTimeout(this.coverPreloadTimer);
      this.coverPreloadTimer = -1;
    }
  }

  /** 拖动中预取下一张封面：合并到下一次事件循环，避免逐帧触发解码队列与日志。 */
  private scheduleCoverPreload(offset: number): void {
    this.coverPendingPreloadOffset = offset;
    if (this.coverPreloadTimer >= 0) {
      return;
    }
    this.coverPreloadTimer = setTimeout(() => {
      this.coverPreloadTimer = -1;
      const first: number = this.coverPendingPreloadOffset;
      const dir: number = first >= 0 ? 1 : -1;
      this.preloadCoverAtOffset(first, true);
      this.preloadCoverAtOffset(first + dir, true);
    }, 0);
  }

  private resetCoverSwipeState(): void {
    this.coverSwipeToken++;
    this.clearCoverSwipeTimer();
    this.coverSwipeDragging = false;
    this.coverSwipeAnimating = false;
    this.coverSwipeCommitted = false;
    this.coverSwipeSourceSongId = '';
    this.coverSwipeRawOffsetX = 0;
    this.coverSwipeTargets.clear();
    this.clearCoverSwipeVisualState();
  }

  private clearCoverSwipeVisualState(): void {
    if (this.coverSwipeBaseSongId.length > 0) {
      this.coverSwipeBaseSongId = '';
    }
    if (this.coverSwipeBasePath.length > 0) {
      this.coverSwipeBasePath = '';
    }
    if (this.coverSwipeTargetSongId.length > 0) {
      this.coverSwipeTargetSongId = '';
    }
    if (this.coverSwipePreviewPath.length > 0) {
      this.coverSwipePreviewPath = '';
    }
    if (this.coverSwipeDirection !== 0) {
      this.coverSwipeDirection = 0;
    }
    if (this.coverSwipeOffsetX !== 0) {
      this.coverSwipeOffsetX = 0;
    }
    this.coverSwipePreviewSelected = false;
    this.coverSwipeCommitSteps = 0;
    this.coverSwipeCommitSongId = '';
    this.coverSwipeLastPreviewOffset = 0;
  }

  /** 相对当前歌曲 offset 步的目标快照（0=当前曲；单次拖拽会话内缓存）。 */
  private targetAt(offset: number): CoverSwipeTarget {
    if (offset === 0) {
      const current: CoverSwipeTarget = new CoverSwipeTarget();
      const song: Song | undefined = this.vm.currentSong();
      current.songId = song !== undefined ? song.id : this.currentSongId;
      current.coverPath = song !== undefined ? song.coverPath : this.cover;
      return current;
    }
    const cached: CoverSwipeTarget | undefined = this.coverSwipeTargets.get(offset);
    if (cached !== undefined) {
      return cached;
    }
    const song: Song | undefined = this.vm.peekRelativeSong(offset);
    const target: CoverSwipeTarget = new CoverSwipeTarget();
    if (song !== undefined) {
      target.songId = song.id;
      target.coverPath = song.coverPath;
    }
    this.coverSwipeTargets.set(offset, target);
    return target;
  }

  private preloadCoverAtOffset(offset: number, urgent: boolean = false): void {
    if (offset === 0) {
      return;
    }
    const song: Song | undefined = this.vm.peekRelativeSong(offset);
    if (song !== undefined && song.coverPath.length > 0) {
      preloadCoverForVp(song.coverPath, Theme.MINI_COVER, this.getUIContext(), urgent);
    }
  }

  /** 1:1 循环步进：每越过一整张封面，基线切到刚滑过的那首，预览换到下一首；边界处冻结。 */
  private applyCoverSwipeScrubState(state: CoverSwipeScrubState): void {
    if (state.direction === 0) {
      this.clearCoverSwipeVisualState();
      return;
    }
    const direction: number = state.direction;
    const baseOffset: number = direction * state.passedSteps;
    const previewOffset: number = direction * (state.passedSteps + 1);
    const baseTarget: CoverSwipeTarget = this.targetAt(baseOffset);
    if (baseTarget.songId.length === 0) {
      this.freezeCoverSwipeAt(0, direction);
      return;
    }
    const previewTarget: CoverSwipeTarget = this.targetAt(previewOffset);
    const previewValid: boolean = previewTarget.songId.length > 0 &&
      previewTarget.songId !== baseTarget.songId;
    if (!previewValid) {
      this.freezeCoverSwipeAt(state.passedSteps, direction);
      return;
    }
    const nextBaseSongId: string = state.passedSteps > 0 ? baseTarget.songId : '';
    const nextBasePath: string = state.passedSteps > 0 ? baseTarget.coverPath : '';
    // 先写基线/预览目标，最后写方向与位移：即使参数分批生效也不会先出现“位移归零但基线未切”的旧图帧。
    if (this.coverSwipeBaseSongId !== nextBaseSongId) {
      this.coverSwipeBaseSongId = nextBaseSongId;
    }
    if (this.coverSwipeBasePath !== nextBasePath) {
      this.coverSwipeBasePath = nextBasePath;
    }
    if (this.coverSwipePreviewPath !== previewTarget.coverPath) {
      this.coverSwipePreviewPath = previewTarget.coverPath;
    }
    if (this.coverSwipeTargetSongId !== previewTarget.songId) {
      this.coverSwipeTargetSongId = previewTarget.songId;
    }
    if (this.coverSwipeDirection !== direction) {
      this.coverSwipeDirection = direction;
    }
    if (this.coverSwipeOffsetX !== state.visualOffsetX) {
      this.coverSwipeOffsetX = state.visualOffsetX;
    }
    this.coverSwipePreviewSelected = state.previewSelected;
    this.coverSwipeCommitSteps = state.commitSteps;
    this.coverSwipeCommitSongId = state.previewSelected ? previewTarget.songId : baseTarget.songId;
    if (this.coverSwipeLastPreviewOffset !== previewOffset) {
      this.coverSwipeLastPreviewOffset = previewOffset;
      this.scheduleCoverPreload(previewOffset + direction);
    }
  }

  private freezeCoverSwipeAt(passedSteps: number, direction: number): void {
    this.coverSwipePreviewSelected = false;
    if (passedSteps <= 0) {
      this.coverSwipeOffsetX = 0;
      this.clearCoverSwipeVisualState();
      return;
    }
    const baseTarget: CoverSwipeTarget = this.targetAt(direction * passedSteps);
    if (baseTarget.songId.length === 0) {
      this.coverSwipeOffsetX = 0;
      this.clearCoverSwipeVisualState();
      return;
    }
    this.coverSwipeBaseSongId = baseTarget.songId;
    this.coverSwipeBasePath = baseTarget.coverPath;
    this.coverSwipeTargetSongId = '';
    this.coverSwipePreviewPath = '';
    this.coverSwipeDirection = direction;
    this.coverSwipeOffsetX = 0;
    this.coverSwipeCommitSteps = direction * passedSteps;
    this.coverSwipeCommitSongId = baseTarget.songId;
    this.coverSwipeLastPreviewOffset = direction * passedSteps;
  }

  private updateCoverSwipe(offsetX: number): void {
    if (!this.coverSwipeDragging || this.coverSwipeAnimating || this.coverSwipeCommitted) {
      return;
    }
    this.coverSwipeRawOffsetX = offsetX;
    const state: CoverSwipeScrubState = resolveCoverSwipeScrub(
      offsetX, this.coverSwipeSpan(), SWIPE_COMMIT_RATIO);
    this.applyCoverSwipeScrubState(state);
  }

  private beginCoverSwipe(offsetX: number): void {
    if (this.coverSwipeAnimating || this.coverSwipeCommitted) {
      return;
    }
    this.preloadAdjacentCoversUrgent();
    this.clearCoverSwipeTimer();
    this.coverSwipeToken++;
    this.coverSwipeDragging = true;
    this.coverSwipeSourceSongId = this.currentSongId;
    this.coverSwipeRawOffsetX = 0;
    this.coverSwipeTargets.clear();
    this.clearCoverSwipeVisualState();
    this.updateCoverSwipe(offsetX);
  }

  private settleCoverSwipe(): void {
    if (this.coverSwipeAnimating) {
      return;
    }
    if (Math.abs(this.coverSwipeOffsetX) <= COVER_SWIPE_OFFSET_EPSILON) {
      this.resetCoverSwipeState();
      this.preloadAdjacentCovers();
      return;
    }
    const token: number = this.coverSwipeToken;
    this.coverSwipeAnimating = true;
    this.getUIContext().animateTo({
      duration: COVER_SWIPE_ANIM_MS,
      curve: Theme.EASE,
      onFinish: () => {
        if (token !== this.coverSwipeToken) {
          return;
        }
        this.resetCoverSwipeState();
      }
    }, () => {
      this.coverSwipeOffsetX = 0;
    });
  }

  private endCoverSwipe(): void {
    if (!this.coverSwipeDragging || this.coverSwipeAnimating || this.coverSwipeCommitted) {
      return;
    }
    this.coverSwipeDragging = false;
    const state: CoverSwipeScrubState = resolveCoverSwipeScrub(
      this.coverSwipeRawOffsetX, this.coverSwipeSpan(), SWIPE_COMMIT_RATIO);
    if (state.direction === 0 || state.commitSteps === 0) {
      this.settleCoverSwipe();
      return;
    }
    this.applyCoverSwipeScrubState(state);
    const commitSteps: number = this.coverSwipeCommitSteps;
    const commitSongId: string = this.coverSwipeCommitSongId;
    if (commitSteps === 0 || commitSongId.length === 0) {
      this.settleCoverSwipe();
      return;
    }
    if (this.coverSwipePreviewSelected) {
      this.commitPreviewCoverSwipe(commitSteps, commitSongId);
      return;
    }
    this.commitBaseCoverSwipe(commitSteps, commitSongId);
  }

  private cancelCoverSwipe(): void {
    if (!this.coverSwipeDragging || this.coverSwipeAnimating || this.coverSwipeCommitted) {
      return;
    }
    this.coverSwipeDragging = false;
    this.settleCoverSwipe();
  }

  /** 提交预览层：滑到满幅后切到预览目标曲。 */
  private commitPreviewCoverSwipe(offsetSteps: number, targetSongId: string): void {
    if (this.coverSwipeAnimating) {
      return;
    }
    const span: number = this.coverSwipeSpan();
    const target: number = offsetSteps > 0 ? -span : span;
    const token: number = this.coverSwipeToken;
    this.coverSwipeAnimating = true;
    this.getUIContext().animateTo({
      duration: COVER_SWIPE_ANIM_MS,
      curve: Theme.EASE,
      onFinish: () => {
        if (token !== this.coverSwipeToken) {
          return;
        }
        this.coverSwipeAnimating = false;
        this.finishCommitCoverSwipe(token, offsetSteps, targetSongId);
      }
    }, () => {
      this.coverSwipeOffsetX = target;
    });
  }

  /** 提交基线层：余量回中后切到已越过的基线目标曲（可跨多首）。 */
  private commitBaseCoverSwipe(offsetSteps: number, targetSongId: string): void {
    if (this.coverSwipeAnimating) {
      return;
    }
    const token: number = this.coverSwipeToken;
    if (Math.abs(this.coverSwipeOffsetX) <= COVER_SWIPE_OFFSET_EPSILON) {
      this.coverSwipeOffsetX = 0;
      this.finishCommitCoverSwipe(token, offsetSteps, targetSongId);
      return;
    }
    this.coverSwipeAnimating = true;
    this.getUIContext().animateTo({
      duration: COVER_SWIPE_ANIM_MS,
      curve: Theme.EASE,
      onFinish: () => {
        if (token !== this.coverSwipeToken) {
          return;
        }
        this.coverSwipeAnimating = false;
        this.finishCommitCoverSwipe(token, offsetSteps, targetSongId);
      }
    }, () => {
      this.coverSwipeOffsetX = 0;
    });
  }

  private finishCommitCoverSwipe(token: number, offsetSteps: number, targetSongId: string): void {
    if (this.currentSongId !== this.coverSwipeSourceSongId) {
      this.resetCoverSwipeState();
      return;
    }
    this.coverSwipeCommitted = true;
    this.coverSwipeCommitTimer = setTimeout(() => {
      this.coverSwipeCommitTimer = -1;
      if (token !== this.coverSwipeToken) {
        return;
      }
      this.recoverUnconsumedCoverSwipe(token);
    }, COVER_SWIPE_COMMIT_FALLBACK_MS);
    coverSlideState.arm(offsetSteps);
    this.vm.playSongById(targetSongId);
  }

  private recoverUnconsumedCoverSwipe(token: number): void {
    if (token !== this.coverSwipeToken || !this.coverSwipeCommitted) {
      return;
    }
    this.coverSwipeCommitted = false;
    this.coverSwipeAnimating = true;
    this.getUIContext().animateTo({
      duration: COVER_SWIPE_ANIM_MS,
      curve: Theme.EASE,
      onFinish: () => {
        if (token !== this.coverSwipeToken) {
          return;
        }
        this.resetCoverSwipeState();
      }
    }, () => {
      this.coverSwipeOffsetX = 0;
    });
  }

  private handleCoverSwipeCommitConsumed(): void {
    if (!this.coverSwipeCommitted) {
      return;
    }
    this.resetCoverSwipeState();
    this.preloadAdjacentCovers();
  }

  private currentTitleForUi(): string {
    const song: Song | undefined = this.vm.currentSong();
    return song !== undefined ? I18n.displaySongTitle(song.title) : this.title;
  }

  private currentArtistForUi(): string {
    const song: Song | undefined = this.vm.currentSong();
    return song !== undefined ? I18n.displayArtist(song.artist) : this.artist;
  }

  /** 当前歌曲封面路径实时读取：封面补全时 coverVersion 变化会重跑 build 并拿到新路径。 */
  private currentCoverForUi(): string {
    const song: Song | undefined = this.vm.currentSong();
    return song !== undefined ? song.coverPath : this.cover;
  }

  private previousSong(): Song | undefined {
    return this.vm.peekPreviousSong();
  }

  private nextSong(): Song | undefined {
    return this.vm.peekNextSong();
  }

  /** 提前把前后多首邻曲封面按迷你封面解码档位预热进内存缓存，避免跟手预览先显示默认封面。 */
  private preloadAdjacentCovers(): void {
    if (this.currentSongId.length === 0) {
      return;
    }
    for (let offset = 1; offset <= COVER_SWIPE_PRELOAD_STEPS; offset++) {
      this.preloadCoverAtOffset(offset);
      this.preloadCoverAtOffset(-offset);
    }
  }

  /** 拖动开始/跨步时紧急预取近邻（可见优先级，可提升已排队的后台请求）。 */
  private preloadAdjacentCoversUrgent(): void {
    if (this.currentSongId.length === 0) {
      return;
    }
    const urgentSteps: number = Math.min(COVER_SWIPE_PRELOAD_STEPS, COVER_SWIPE_URGENT_PRELOAD_STEPS);
    for (let offset = 1; offset <= urgentSteps; offset++) {
      this.preloadCoverAtOffset(offset, true);
      this.preloadCoverAtOffset(-offset, true);
    }
    for (let offset = urgentSteps + 1; offset <= COVER_SWIPE_PRELOAD_STEPS; offset++) {
      this.preloadCoverAtOffset(offset);
      this.preloadCoverAtOffset(-offset);
    }
  }

  private previousTitle(): string {
    const song: Song | undefined = this.previousSong();
    return song !== undefined ? I18n.displaySongTitle(song.title) : '';
  }

  private previousArtist(): string {
    const song: Song | undefined = this.previousSong();
    return song !== undefined ? I18n.displayArtist(song.artist) : '';
  }

  private nextTitle(): string {
    const song: Song | undefined = this.nextSong();
    return song !== undefined ? I18n.displaySongTitle(song.title) : '';
  }

  private nextArtist(): string {
    const song: Song | undefined = this.nextSong();
    return song !== undefined ? I18n.displayArtist(song.artist) : '';
  }

  private ringSize(): number {
    return Theme.MINI_COVER + COVER_PROGRESS_RING_STROKE * 2;
  }

  @Builder
  SongInfo(title: string, artist: string, current: boolean) {
    Column({ space: TEXT_LINE_GAP }) {
      if (current) {
        Text(title)
          .width('100%')
          .fontSize(Theme.F_LIST_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.TEXT_1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.MARQUEE })
          .marqueeOptions({
            start: !this.swipeAnimating && Math.abs(this.swipeOffsetX) < MARQUEE_EPSILON,
            fadeout: true
          })
        Text(artist)
          .width('100%')
          .fontSize(Theme.F_SECONDARY)
          .fontColor(Theme.TEXT_2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      } else {
        Text(title)
          .width('100%')
          .fontSize(Theme.F_LIST_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.TEXT_1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(artist)
          .width('100%')
          .fontSize(Theme.F_SECONDARY)
          .fontColor(Theme.TEXT_2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .accessibilityLevel(current ? 'auto' : 'no')
    .accessibilityGroup(current)
  }

  build() {
    Column() {
      Row() {
        Stack() {
          CoverArt({
            path: this.currentCoverForUi(),
            dimension: Theme.MINI_COVER,
            radius: Theme.MINI_COVER_RADIUS,
            showBorder: false,
            contentScale: Theme.MINI_COVER_CONTENT_SCALE,
            version: this.vm.coverVersion,
            clearOnPathChange: true,
            slideOnPathChange: true,
            slideDirection: coverSlideState.direction,
            foregroundSyncSeq: this.vm.coverForegroundSyncSeq,
            currentSongId: this.currentSongId,
            swipeOffsetX: this.coverSwipeOffsetX,
            swipeDirection: this.coverSwipeDirection,
            swipePreviewPath: this.coverSwipePreviewPath,
            swipeBasePath: this.coverSwipeBasePath,
            swipeBaseSongId: this.coverSwipeBaseSongId,
            swipeCommitted: this.coverSwipeCommitted,
            onSwipeCommitConsumed: () => {
              this.handleCoverSwipeCommitConsumed();
            }
          })

          MiniProgressRing({
            vm: this.vm,
            ringSize: this.ringSize(),
            strokeWidth: COVER_PROGRESS_RING_STROKE
          })
        }
        .width(Theme.MINI_COVER)
        .height(Theme.MINI_COVER)
        // 保持封面与文本原有间距。
        .margin({ right: MINI_PLAYER_HORIZONTAL_GAP })
        .opacity(this.miniCoverHidden ? 0 : 1)
        .accessibilityLevel('no')
        .onAreaChange((oldValue: Area, newValue: Area) => {
          this.onCoverArea(
            Number(newValue.globalPosition.x),
            Number(newValue.globalPosition.y),
            Theme.MINI_COVER
          );
        })
        .onClick(() => {
          this.onOpenPlayer();
        })
        .gesture(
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
            })
        )

        Stack({ alignContent: Alignment.TopStart }) {
          if (this.hasTextWidth() && Math.abs(this.swipeOffsetX) > SWIPE_EPSILON) {
            Column() {
              this.SongInfo(this.previousTitle(), this.previousArtist(), false)
            }
            .width('100%')
            .translate({ x: -this.textWidth + this.swipeOffsetX })

            Column() {
              this.SongInfo(this.nextTitle(), this.nextArtist(), false)
            }
            .width('100%')
            .translate({ x: this.textWidth + this.swipeOffsetX })
          }

          MiniPlayerNowText({
            vm: this.vm,
            title: this.currentTitleForUi(),
            artist: this.currentArtistForUi(),
            wide: this.isWideForLyric(),
            marqueeActive: !this.swipeAnimating && Math.abs(this.swipeOffsetX) < MARQUEE_EPSILON,
            swiping: this.isTrackChangeSwiping()
          })
            .translate({ x: this.swipeOffsetX })
            .accessibilityGroup(true)
        }
        .layoutWeight(1)
        .clip(true)
        .onAreaChange((_oldValue: Area, newValue: Area) => {
          const measured: number = Number(newValue.width);
          if (!Number.isNaN(measured) && measured > 0) {
            this.textWidth = measured;
            this.swipeOffsetX = Math.max(-this.textWidth, Math.min(this.textWidth, this.swipeOffsetX));
          }
        })
        .accessibilityGroup(true)
        .accessibilityDescription(I18n.t('open_player_a11y'))
        .onClick(() => {
          this.onOpenPlayer();
        })

        PlayCircle({
          diameter: Theme.CONTROL_VISUAL_SIZE,
          hitSize: Theme.HIT_SIZE,
          playing: this.vm.isPlaying,
          onPressDown: () => {
            this.playDown();
          },
          onPressUp: () => {
            this.playUp();
          },
          onTap: () => {
            this.vm.toggle();
          }
        })
          .scale({ x: this.playScale, y: this.playScale })
          // 36vp 圆圈外有 2vp 热区余量，视觉上仍保持文本到圆圈的 14vp 间距。
          .margin({ left: MINI_PLAYER_HORIZONTAL_GAP })

        TapButton({
          iconName: 'next',
          hitSize: Theme.HIT_SIZE,
          bg: Theme.TRANSPARENT,
          iconSize: Theme.ICON_SIZE_DEFAULT,
          color: Theme.TEXT_1,
          accessibilityLabel: I18n.t('next_track'),
          onPressDown: () => {
            this.nextDown();
          },
          onPressUp: () => {
            this.nextUp();
          },
          onTap: () => {
            this.requestNextTrack();
          }
        })
          .scale({ x: this.nextScale, y: this.nextScale })
          .translate({ x: this.nextShift })
          // 圆圈右余量 2 + 图标左余量 8 + 8 = 18vp 视觉净距。
          .margin({ left: MINI_PLAYER_TRAILING_GAP })

        TapButton({
          iconName: 'play-queue',
          hitSize: Theme.HIT_SIZE,
          bg: Theme.TRANSPARENT,
          iconSize: HEADER_ACTION_ICON_SIZE,
          color: Theme.TEXT_1,
          accessibilityLabel: I18n.t('play_queue_title'),
          onPressDown: () => {
            this.queueDown();
          },
          onPressUp: () => {
            this.queueUp();
          },
          onTap: () => {
            this.onOpenQueue();
          }
        })
          .scale({ x: this.queueScale, y: this.queueScale })
          // 下一首图标右余量 8 + 队列图标左余量 9 + 1 = 18vp 视觉净距。
          .margin({ left: NEXT_OPTICAL_GAP })
      }
      .width('100%')
      // 撑满 64vp 高度并依赖 Row 默认交叉轴居中，上下内边距收小后封面与普通态文本仍保持在胶囊中心。
      .height('100%')
      .padding({
        left: MINI_PLAYER_HORIZONTAL_GAP,
        right: MINI_PLAYER_TRAILING_GAP,
        top: MINI_PLAYER_VERTICAL_PADDING,
        bottom: MINI_PLAYER_VERTICAL_PADDING
      })
    }
    .width('100%')
    .height(Theme.MINI_PLAYER_HEIGHT)
    // 深色用系统背景模糊；浅色用白色胶囊 + 细边框 + 轻阴影。
    .backgroundColor(Theme.isDark ? Color.Transparent : Theme.BG_ELEV)
    .backgroundEffect({
      radius: Theme.isDark ? VisualLevel.glassBlur() : 0,
      saturation: Theme.isDark ? PLAYER_GLASS_SATURATION : 1,
      brightness: PLAYER_GLASS_BRIGHTNESS,
      color: Theme.isDark ? Theme.WHITE_08 : Color.Transparent
    })
    .borderRadius(Theme.MINI_PLAYER_RADIUS)
    .border({
      width: Theme.isDark ? 0 : Theme.HAIRLINE_WIDTH,
      color: Theme.CONTROL_BORDER,
      radius: Theme.MINI_PLAYER_RADIUS
    })
    .clip(true)
    .shadow(Theme.isDark
      ? { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 }
      : {
        radius: Theme.SHADOW_MINI_RADIUS,
        color: Theme.SHADOW_CARD,
        offsetX: 0,
        offsetY: Theme.SHADOW_OFFSET_Y
      })
    .gesture(
      GestureGroup(GestureMode.Exclusive,
        PanGesture({ fingers: 1, direction: PanDirection.Left, distance: 24 })
          .onActionUpdate((event: GestureEvent) => {
            this.updateSwipe(event.offsetX);
          })
          .onActionEnd(() => {
            this.finishSwipe();
          })
          .onActionCancel(() => {
            this.settleSwipe();
          }),
        PanGesture({ fingers: 1, direction: PanDirection.Right, distance: 24 })
          .onActionUpdate((event: GestureEvent) => {
            this.updateSwipe(event.offsetX);
          })
          .onActionEnd(() => {
            this.finishSwipe();
          })
          .onActionCancel(() => {
            this.settleSwipe();
          })
      )
    )
    .onClick(() => {
      this.onOpenPlayer();
    })
    .accessibilityCustomActions([
      {
        name: I18n.t('previous_track'),
        onAction: () => {
          this.requestPreviousTrack();
        }
      },
      {
        name: I18n.t('next_track'),
        onAction: () => {
          this.requestNextTrack();
        }
      }
    ])
  }
}
