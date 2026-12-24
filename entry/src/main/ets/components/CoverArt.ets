import { image } from '@kit.ImageKit';
import { Theme } from '../common/Theme';
import { CoverCacheHit, getCoverAccess } from '../common/CoverAccess';
import { CoverLoadGuard } from '../common/CoverLoadGuard';
import { quantizeCoverDecodeSize } from '../common/CoverSizes';

const SLIDE_SETTLE_DELAY_MS: number = 20;
const SLIDE_START_DELAY_MS: number = 20;
const SLIDE_DURATION_MS: number = 220;
/** 提交提升后延迟复位父级跟手状态，留出 3~4 帧让提升后的底层封面先完成渲染。 */
const SWIPE_COMMIT_CONSUME_SETTLE_MS: number = 64;
/** 列表快速滑动时延迟发起解码，避免已回收行占满封面队列。 */
const LOAD_DEFER_MS: number = 90;
const COVER_PRIORITY_UPGRADE: number = 1;
const COVER_PRIORITY_VISIBLE: number = 2;
/** 每个 CoverArt 实例的 owner id；共享请求按 owner 释放。 */
let nextCoverOwnerId: number = 1;

/** 封面：有图显示图，无图显示渐变占位，绝不留空白。 */
@ComponentV2
export struct CoverArt {
  @Param path: string = '';
  @Param version: number = 0;
  @Param clearOnPathChange: boolean = false;
  @Param slideOnPathChange: boolean = false;
  /** 切换方向：>= 0 下一首（旧图左出、新图右入）；< 0 上一首（反向）。 */
  @Param slideDirection: number = 1;
  /** 回前台封面同步序号：变化时取消推拉并立即展示当前封面。 */
  @Param foregroundSyncSeq: number = 0;
  /** 当前歌曲身份：与封面路径配合识别相同封面路径/无封面的切歌。 */
  @Param currentSongId: string = '';
  /** 播放页封面跟手切歌累计位移（vp，负值向左/下一首，正值向右/上一首）。 */
  @Param swipeOffsetX: number = 0;
  /** 播放页封面跟手切歌方向：>0 下一首（左滑），<0 上一首（右滑），0 无。 */
  @Param swipeDirection: number = 0;
  /** 跟手切歌预览层（下一张）封面路径（随拖拽段实时更新）。 */
  @Param swipePreviewPath: string = '';
  /** 跟手切歌基线层（已越过整张后成为基线的歌曲）封面路径；配合 swipeBaseSongId 判断是否覆盖当前底层。 */
  @Param swipeBasePath: string = '';
  /** 跟手切歌基线层歌曲 id：非空表示拖动中基线切换为该曲（即使无封面也显示默认图，不回落旧曲封面）。 */
  @Param swipeBaseSongId: string = '';
  /** 提交态：已滑到目标曲并等待切歌完成，用于把已加载的拖动目标层（基线或预览）提升为底层封面。 */
  @Param swipeCommitted: boolean = false;
  /** 提交提升完成后通知父级复位跟手状态。 */
  @Event onSwipeCommitConsumed: () => void = () => {
  };
  /** 列表场景关闭入场缩放动画，避免切标签/批量补封面时大量动画叠加。 */
  @Param revealAnimation: boolean = true;
  /** 列表场景延迟加载封面，快速滑动时被回收的行不会占用解码队列。 */
  @Param deferLoad: boolean = false;
  @Param dimension: number = 200;
  /** 解码目标尺寸（vp）；共享封面动画中用固定的大尺寸解码，避免放大后模糊。 */
  @Param decodeDimension: number = 0;
  @Param radius: number = Theme.R_COVER;
  @Param showBorder: boolean = true;
  @Param contentScale: number = 1;
  /** 内容缩放变化时的隐式动画时长（ms）：共享封面转场使用，默认 0 不启用。 */
  @Param contentScaleAnimMs: number = 0;
  /** 填满父容器尺寸：共享封面转场由外层动画容器负责尺寸动画与圆角裁切。 */
  @Param fillParent: boolean = false;
  @Local private pixelMap: image.PixelMap | undefined = undefined;
  @Local private defaultArtwork: image.PixelMap | undefined = undefined;
  @Local private hasCover: boolean = false;
  @Local private coverScale: number = 1;
  @Local private nextPixelMap: image.PixelMap | undefined = undefined;
  @Local private nextHasCover: boolean = false;
  @Local private sliding: boolean = false;
  @Local private slideProgress: number = 0;
  @Local private slideDir: number = 1;
  /**
   * 跟手切歌拖动层：两个持久槽位轮流承载基线/预览角色（乒乓），跨步时只更新离屏槽位，
   * 居中槽位的 Image 节点与 PixelMap 全程不变，避免每跨一步换源闪帧。
   */
  @Local private swipeSlot0Path: string = '';
  @Local private swipeSlot0Assigned: boolean = false;
  @Local private swipeSlot0PixelMap: image.PixelMap | undefined = undefined;
  @Local private swipeSlot0HasCover: boolean = false;
  @Local private swipeSlot1Path: string = '';
  @Local private swipeSlot1Assigned: boolean = false;
  @Local private swipeSlot1PixelMap: image.PixelMap | undefined = undefined;
  @Local private swipeSlot1HasCover: boolean = false;
  @Local private swipeBaseSlot: number = 1;
  private swipeSlot0Token: number = 0;
  private swipeSlot1Token: number = 0;
  private swipeSlot0LoadingPath: string = '';
  private swipeSlot1LoadingPath: string = '';
  private handledSwipeBasePath: string = '';
  private handledSwipeBaseSongId: string = '';
  /** 提交后目标图已提升为底层封面：不再用拖动基线层覆盖底层，避免复位瞬间基底层换源/换分支。 */
  @Local private swipeBasePromoted: boolean = false;
  /** 提交提升窗口内保留居中槽位继续显示（平移归 0），直到底层同图完成绘制，避免松手瞬间换节点/换源闪帧。 */
  @Local private swipePromotedSlot: number = -1;
  /** 槽位专用可取消解码 owner（可见优先级，路径切换/复位/销毁时释放）。 */
  private swipeSlot0OwnerId: number = nextCoverOwnerId++;
  private swipeSlot1OwnerId: number = nextCoverOwnerId++;
  private coverLoadGuard: CoverLoadGuard = new CoverLoadGuard();
  private slideToken: number = 0;
  private slideStartTimer: number = -1;
  private slideSettleTimer: number = -1;
  private slideCleanupTimer: number = -1;
  private swipeConsumeTimer: number = -1;
  private handleForegroundSyncSeq: number = 0;
  private currentPath: string = '';
  private nextPath: string = '';
  private loadTimer: number = -1;
  private ownerId: number = nextCoverOwnerId++;
  private upgradePending: boolean = false;

  aboutToAppear(): void {
    this.handleForegroundSyncSeq = this.foregroundSyncSeq;
    this.adoptLoadedDefaultArtwork();
    this.loadDefaultArtwork();
    this.handledSwipeBasePath = this.swipeBasePath;
    this.handledSwipeBaseSongId = this.swipeBaseSongId;
    this.reconcileSwipeSlots();
    this.applyCachedCover();
    if (this.isSatisfiedFromCache()) {
      // 内存缓存已是目标尺寸：无需 90ms 延迟 load，快速滚动时每行少一个定时器。
      this.currentPath = this.path;
      return;
    }
    this.scheduleLoad();
  }

  /** 默认封面已生成时同步取用，避免新建行先渲染纯黑占位、下一帧再重建为默认图。 */
  private adoptLoadedDefaultArtwork(): void {
    if (this.defaultArtwork !== undefined) {
      return;
    }
    const access = getCoverAccess();
    if (access !== undefined) {
      this.defaultArtwork = access.peekDefaultArtwork();
    }
  }

  private isSatisfiedFromCache(): boolean {
    return this.path.length > 0 && this.hasCover &&
      !this.upgradePending && this.coverLoadGuard.isLoaded(this.path);
  }

  aboutToDisappear(): void {
    this.cancelScheduledLoad();
    this.clearSlideTimers();
    if (this.swipeConsumeTimer >= 0) {
      clearTimeout(this.swipeConsumeTimer);
      this.swipeConsumeTimer = -1;
    }
    this.releaseCoverOwner();
    // 使仍在解码的旧请求失效，避免已离开的行使 @State 回写。
    this.coverLoadGuard.begin();
    this.slideToken++;
    this.clearSwipeSlots();
  }

  private clearSlideTimers(): void {
    if (this.slideStartTimer >= 0) {
      clearTimeout(this.slideStartTimer);
      this.slideStartTimer = -1;
    }
    if (this.slideSettleTimer >= 0) {
      clearTimeout(this.slideSettleTimer);
      this.slideSettleTimer = -1;
    }
    if (this.slideCleanupTimer >= 0) {
      clearTimeout(this.slideCleanupTimer);
      this.slideCleanupTimer = -1;
    }
  }

  private resetNextLayer(): void {
    this.sliding = false;
    this.slideProgress = 0;
    this.nextPixelMap = undefined;
    this.nextHasCover = false;
    this.nextPath = '';
  }

  private releaseCoverOwner(): void {
    const access = getCoverAccess();
    if (access !== undefined) {
      access.releaseCover(this.ownerId);
    }
  }

  private scheduleLoad(): void {
    if (!this.deferLoad) {
      this.load();
      return;
    }
    this.cancelScheduledLoad();
    this.loadTimer = setTimeout(() => {
      this.loadTimer = -1;
      this.load();
    }, LOAD_DEFER_MS);
  }

  private cancelScheduledLoad(): void {
    if (this.loadTimer >= 0) {
      clearTimeout(this.loadTimer);
      this.loadTimer = -1;
    }
  }

  private releaseSwipeOwner(owner: number): void {
    const access = getCoverAccess();
    if (access !== undefined) {
      access.releaseCover(owner);
    }
  }

  /** 基线覆盖开关：纯计算（build 同帧求值），避免 @Monitor 滞后一帧造成基底层换源。 */
  private swipeBaseActive(): boolean {
    return !this.swipeBasePromoted && this.swipeBaseSongId.length > 0 &&
      this.swipeBasePath !== this.path;
  }

  private slotAssigned(slot: number): boolean {
    return slot === 0 ? this.swipeSlot0Assigned : this.swipeSlot1Assigned;
  }

  private slotPath(slot: number): string {
    return slot === 0 ? this.swipeSlot0Path : this.swipeSlot1Path;
  }

  private slotOwner(slot: number): number {
    return slot === 0 ? this.swipeSlot0OwnerId : this.swipeSlot1OwnerId;
  }

  private slotReadyForPath(slot: number, targetPath: string): boolean {
    if (!this.slotAssigned(slot) || this.slotPath(slot) !== targetPath) {
      return false;
    }
    if (targetPath.length === 0) {
      return true;
    }
    return slot === 0 ? (this.swipeSlot0HasCover && this.swipeSlot0PixelMap !== undefined) :
      (this.swipeSlot1HasCover && this.swipeSlot1PixelMap !== undefined);
  }

  private findSlotForPath(targetPath: string, excludeSlot: number): number {
    if (excludeSlot !== 0 && this.swipeSlot0Assigned && this.swipeSlot0Path === targetPath) {
      return 0;
    }
    if (excludeSlot !== 1 && this.swipeSlot1Assigned && this.swipeSlot1Path === targetPath) {
      return 1;
    }
    return -1;
  }

  private findReadySlotForPath(targetPath: string): number {
    if (this.slotReadyForPath(0, targetPath)) {
      return 0;
    }
    if (this.slotReadyForPath(1, targetPath)) {
      return 1;
    }
    return -1;
  }

  /** 复位拖动槽位：使在途解码失效并释放槽位 owner；槽位图层隐藏。 */
  private clearSwipeSlots(): void {
    this.swipeSlot0Token++;
    this.swipeSlot1Token++;
    this.swipeSlot0LoadingPath = '';
    this.swipeSlot1LoadingPath = '';
    this.swipeSlot0Assigned = false;
    this.swipeSlot0Path = '';
    this.swipeSlot0HasCover = false;
    this.swipeSlot0PixelMap = undefined;
    this.swipeSlot1Assigned = false;
    this.swipeSlot1Path = '';
    this.swipeSlot1HasCover = false;
    this.swipeSlot1PixelMap = undefined;
    this.swipeBaseSlot = 1;
    this.swipePromotedSlot = -1;
    const access = getCoverAccess();
    if (access !== undefined) {
      access.releaseCover(this.swipeSlot0OwnerId);
      access.releaseCover(this.swipeSlot1OwnerId);
    }
  }

  private resetSlotToPlaceholder(slot: number): void {
    this.clearSlotImage(slot, '');
  }

  private clearSlotImage(slot: number, targetPath: string): void {
    if (slot === 0) {
      this.swipeSlot0Token++;
      this.swipeSlot0LoadingPath = '';
      this.swipeSlot0Assigned = true;
      this.swipeSlot0Path = targetPath;
      this.swipeSlot0HasCover = false;
      this.swipeSlot0PixelMap = undefined;
    } else {
      this.swipeSlot1Token++;
      this.swipeSlot1LoadingPath = '';
      this.swipeSlot1Assigned = true;
      this.swipeSlot1Path = targetPath;
      this.swipeSlot1HasCover = false;
      this.swipeSlot1PixelMap = undefined;
    }
    this.releaseSwipeOwner(this.slotOwner(slot));
  }

  private setSlotImage(slot: number, targetPath: string, map: image.PixelMap): void {
    if (slot === 0) {
      this.swipeSlot0Token++;
      this.swipeSlot0LoadingPath = '';
      this.swipeSlot0Assigned = true;
      this.swipeSlot0Path = targetPath;
      this.swipeSlot0HasCover = true;
      this.swipeSlot0PixelMap = map;
    } else {
      this.swipeSlot1Token++;
      this.swipeSlot1LoadingPath = '';
      this.swipeSlot1Assigned = true;
      this.swipeSlot1Path = targetPath;
      this.swipeSlot1HasCover = true;
      this.swipeSlot1PixelMap = map;
    }
    this.releaseSwipeOwner(this.slotOwner(slot));
  }

  private ensureSlotTarget(slot: number, targetPath: string): void {
    if (this.slotAssigned(slot) && this.slotPath(slot) === targetPath) {
      if (targetPath.length === 0) {
        if (!this.slotReadyForPath(slot, '')) {
          this.resetSlotToPlaceholder(slot);
        }
        return;
      }
      if (this.slotReadyForPath(slot, targetPath)) {
        return;
      }
      const loadingPath: string = slot === 0 ? this.swipeSlot0LoadingPath : this.swipeSlot1LoadingPath;
      if (loadingPath === targetPath) {
        return;
      }
      this.startSlotLoad(slot, targetPath);
      return;
    }
    if (targetPath.length === 0) {
      this.resetSlotToPlaceholder(slot);
      return;
    }
    if (targetPath === this.path && this.hasCover && this.pixelMap !== undefined) {
      this.setSlotImage(slot, targetPath, this.pixelMap);
      return;
    }
    const access = getCoverAccess();
    if (access !== undefined) {
      const targetSize: number = this.targetSize();
      const cached: CoverCacheHit | undefined = access.getCachedCoverHit(targetPath, targetSize);
      if (cached !== undefined && cached.pixelMap !== undefined) {
        this.setSlotImage(slot, targetPath, cached.pixelMap);
        if (cached.size >= targetSize) {
          return;
        }
        this.startSlotLoad(slot, targetPath);
        return;
      }
    }
    this.clearSlotImage(slot, targetPath);
    this.startSlotLoad(slot, targetPath);
  }

  private startSlotLoad(slot: number, targetPath: string): void {
    let token: number = 0;
    if (slot === 0) {
      this.swipeSlot0LoadingPath = targetPath;
      token = ++this.swipeSlot0Token;
    } else {
      this.swipeSlot1LoadingPath = targetPath;
      token = ++this.swipeSlot1Token;
    }
    this.releaseSwipeOwner(this.slotOwner(slot));
    void this.loadSlotAsync(slot, targetPath, token);
  }

  private async loadSlotAsync(slot: number, targetPath: string, token: number): Promise<void> {
    const access = getCoverAccess();
    if (access === undefined) {
      if (slot === 0) {
        this.swipeSlot0LoadingPath = '';
      } else {
        this.swipeSlot1LoadingPath = '';
      }
      return;
    }
    const targetSize: number = this.targetSize();
    const pixelMap: image.PixelMap | undefined =
      await access.acquireCover(targetPath, targetSize, this.slotOwner(slot), COVER_PRIORITY_VISIBLE);
    if (slot === 0) {
      if (token !== this.swipeSlot0Token) {
        return;
      }
      if (!this.swipeSlot0Assigned || this.swipeSlot0Path !== targetPath) {
        this.swipeSlot0LoadingPath = pixelMap === undefined ? targetPath : '';
        return;
      }
      this.swipeSlot0LoadingPath = pixelMap === undefined ? targetPath : '';
      if (pixelMap !== undefined) {
        this.swipeSlot0HasCover = true;
        this.swipeSlot0PixelMap = pixelMap;
      }
    } else {
      if (token !== this.swipeSlot1Token) {
        return;
      }
      if (!this.swipeSlot1Assigned || this.swipeSlot1Path !== targetPath) {
        this.swipeSlot1LoadingPath = pixelMap === undefined ? targetPath : '';
        return;
      }
      this.swipeSlot1LoadingPath = pixelMap === undefined ? targetPath : '';
      if (pixelMap !== undefined) {
        this.swipeSlot1HasCover = true;
        this.swipeSlot1PixelMap = pixelMap;
      }
    }
  }

  /**
   * 按当前基线/预览目标把路径落到两个槽位：路径已在槽位则复用原槽位与 PixelMap（乒乓），
   * 缺失的角色才占用另一槽位并加载；居中槽位在跨步瞬间保持图源不变。
   */
  private reconcileSwipeSlots(): void {
    const baseActive: boolean = this.swipeBaseActive();
    const previewActive: boolean = this.swipePreviewPath.length > 0;
    if (!baseActive && !previewActive) {
      this.clearSwipeSlots();
      return;
    }
    const desiredBasePath: string = baseActive ? this.swipeBasePath : '';
    let baseSlot: number = baseActive ? this.findSlotForPath(desiredBasePath, -1) : -1;
    let previewSlot: number = previewActive ? this.findSlotForPath(this.swipePreviewPath, baseSlot) : -1;
    if (baseActive && baseSlot < 0) {
      baseSlot = previewSlot === 0 ? 1 : 0;
    }
    if (previewActive && previewSlot < 0) {
      previewSlot = baseSlot === 0 ? 1 :
        (baseSlot === 1 ? 0 : (this.swipeBaseSlot === 0 ? 1 : 0));
    }
    if (previewSlot >= 0 && previewSlot === baseSlot) {
      previewSlot = 1 - baseSlot;
    }
    if (baseActive) {
      this.swipeBaseSlot = baseSlot;
      this.ensureSlotTarget(baseSlot, desiredBasePath);
    } else {
      this.swipeBaseSlot = previewSlot === 0 ? 1 : 0;
    }
    if (previewActive) {
      this.ensureSlotTarget(previewSlot, this.swipePreviewPath);
    }
  }

  /**
   * 拖动层角色同帧解析：优先按路径匹配槽位，不依赖 @Monitor 更新顺序；
   * 基线路径不在槽位而预览路径在槽位时，基线占用另一槽位，保证居中预览槽位不换源。
   */
  private renderedBaseSlot(): number {
    if (this.swipePromotedSlot >= 0) {
      return -1;
    }
    if (!this.swipeBaseActive()) {
      return -1;
    }
    if (this.swipeSlot0Assigned && this.swipeSlot0Path === this.swipeBasePath) {
      return 0;
    }
    if (this.swipeSlot1Assigned && this.swipeSlot1Path === this.swipeBasePath) {
      return 1;
    }
    const previewMatch: number = this.findSlotForPath(this.swipePreviewPath, -1);
    if (previewMatch >= 0) {
      return 1 - previewMatch;
    }
    return this.swipeBaseSlot;
  }

  private renderedPreviewSlot(baseSlot: number): number {
    if (this.swipePromotedSlot >= 0) {
      return -1;
    }
    if (baseSlot !== 0 && this.swipeSlot0Assigned && this.swipeSlot0Path === this.swipePreviewPath) {
      return 0;
    }
    if (baseSlot !== 1 && this.swipeSlot1Assigned && this.swipeSlot1Path === this.swipePreviewPath) {
      return 1;
    }
    return baseSlot === 0 ? 1 : 0;
  }

  private swipeSlotTranslate(slot: number): number {
    if (this.swipePromotedSlot === slot) {
      return 0;
    }
    const baseSlot: number = this.renderedBaseSlot();
    if (baseSlot >= 0 && slot === baseSlot) {
      return this.swipeOffsetX;
    }
    if (slot === this.renderedPreviewSlot(baseSlot)) {
      return this.swipeNextLayerX();
    }
    return this.swipeLayerDirection() * this.slideDistance() * 2;
  }

  private swipeSlotVisible(slot: number): boolean {
    if (this.swipePromotedSlot >= 0) {
      return slot === this.swipePromotedSlot && this.swipeMode();
    }
    if (!this.swipeMode()) {
      return false;
    }
    const baseSlot: number = this.renderedBaseSlot();
    if (baseSlot >= 0 && slot === baseSlot) {
      return true;
    }
    return slot === this.renderedPreviewSlot(baseSlot);
  }

  /**
   * 拖动路径/拖动目标变化：复位时清空槽位，否则按角色路径匹配复用/加载槽位。
   * 居中槽位命中时 ensureSlotTarget 不做任何写入，保证 Image 节点与 PixelMap 稳定。
   */
  @Monitor('swipeBasePath', 'swipePreviewPath', 'swipeBaseSongId')
  onSwipePathsChanged(mon?: IMonitor): void {
    const baseSongIdChanged: boolean = this.handledSwipeBaseSongId !== this.swipeBaseSongId;
    const basePathChanged: boolean = this.handledSwipeBasePath !== this.swipeBasePath;
    this.handledSwipeBasePath = this.swipeBasePath;
    this.handledSwipeBaseSongId = this.swipeBaseSongId;
    if (basePathChanged || baseSongIdChanged) {
      this.swipeBasePromoted = false;
      this.swipePromotedSlot = -1;
    }
    if (this.swipeBaseSongId.length === 0 && this.swipePreviewPath.length === 0) {
      // 父级复位拖动状态（两次拖拽之间/提交消费后）：恢复基线覆盖资格并清空槽位。
      this.swipeBasePromoted = false;
      this.swipePromotedSlot = -1;
      this.clearSwipeSlots();
      return;
    }
    this.reconcileSwipeSlots();
  }

  @Monitor('path', 'currentSongId', 'foregroundSyncSeq')
  onPathChanged(mon?: IMonitor): void {
    this.releaseCoverOwner();
    if (this.foregroundSyncSeq !== this.handleForegroundSyncSeq) {
      this.handleForegroundSyncSeq = this.foregroundSyncSeq;
      this.applyImmediateCoverSync();
      return;
    }
    if (this.tryConsumeCommittedSwipe()) {
      return;
    }
    if (!this.slideOnPathChange) {
      if (this.clearOnPathChange) {
        this.hasCover = false;
        this.pixelMap = undefined;
        this.coverLoadGuard.reset();
      }
      this.applyCachedCover();
      if (this.path.length === 0) {
        this.loadDefaultArtwork();
        this.revealPlaceholder();
      }
      this.scheduleLoad();
      return;
    }
    if (this.path.length === 0) {
      this.loadDefaultArtwork();
    }
    this.slideToPath();
  }

  @Monitor('version')
  onVersionChanged(mon?: IMonitor): void {
    if (this.slideOnPathChange) {
      return;
    }
    if (this.isSatisfiedFromCache()) {
      return;
    }
    this.scheduleLoad();
  }

  /** 推拉模式在转场/歌词页等场景关闭时取消在途动画，并立即把当前封面落到静态底层。 */
  @Monitor('slideOnPathChange')
  onSlideModeChanged(mon?: IMonitor): void {
    if (this.slideOnPathChange) {
      return;
    }
    const targetPath: string = this.path;
    const hadTransition: boolean = this.sliding || this.slideProgress > 0;
    const pendingMap: image.PixelMap | undefined = this.nextPixelMap;
    const pendingHasCover: boolean = this.nextHasCover;
    const pendingPath: string = this.nextPath;
    this.clearSlideTimers();
    this.slideToken++;
    this.resetNextLayer();
    if (!hadTransition || this.currentPath === targetPath) {
      return;
    }
    if (targetPath.length === 0) {
      this.pixelMap = undefined;
      this.hasCover = false;
      this.currentPath = '';
      this.coverLoadGuard.reset();
      return;
    }
    if (pendingHasCover && pendingMap !== undefined && pendingPath === targetPath) {
      this.pixelMap = pendingMap;
      this.hasCover = true;
      this.currentPath = targetPath;
      this.coverLoadGuard.markLoaded(targetPath);
      return;
    }
    this.currentPath = '';
    this.load();
  }

  /** 后台切歌回前台：取消推拉定时器/在途动画，直接把当前封面同步到静止底层。 */
  private applyImmediateCoverSync(): void {
    const targetPath: string = this.path;
    const pendingMap: image.PixelMap | undefined = this.nextPixelMap;
    const pendingHasCover: boolean = this.nextHasCover;
    const pendingPath: string = this.nextPath;
    this.clearSlideTimers();
    this.slideToken++;
    this.resetNextLayer();
    if (targetPath.length === 0) {
      this.loadDefaultArtwork();
      this.pixelMap = undefined;
      this.hasCover = false;
      this.currentPath = '';
      this.upgradePending = false;
      this.coverLoadGuard.reset();
      return;
    }
    if (this.currentPath === targetPath && this.hasCover) {
      return;
    }
    if (pendingPath === targetPath && pendingHasCover && pendingMap !== undefined) {
      this.pixelMap = pendingMap;
      this.hasCover = true;
      this.currentPath = targetPath;
      this.upgradePending = false;
      this.coverLoadGuard.markLoaded(targetPath);
      return;
    }
    const access = getCoverAccess();
    const targetSize: number = this.targetSize();
    if (access !== undefined) {
      const hit: CoverCacheHit | undefined = access.getCachedCoverHit(targetPath, targetSize);
      if (hit !== undefined && hit.pixelMap !== undefined) {
        this.pixelMap = hit.pixelMap;
        this.hasCover = true;
        this.currentPath = targetPath;
        this.upgradePending = hit.size < targetSize;
        if (!this.upgradePending) {
          this.coverLoadGuard.markLoaded(targetPath);
          return;
        }
        this.load();
        return;
      }
    }
    this.currentPath = targetPath;
    this.upgradePending = false;
    this.load();
  }

  /** 提交跟手切歌后：把已加载的目标层（拖动基线层或邻曲预览层）提升为底层封面，跳过第二次推拉。 */
  private tryConsumeCommittedSwipe(): boolean {
    if (!this.swipeCommitted) {
      return false;
    }
    this.clearSlideTimers();
    this.slideToken++;
    this.resetNextLayer();
    const targetPath: string = this.path;
    const readySlot: number = this.findReadySlotForPath(targetPath);
    if (readySlot >= 0) {
      this.swipePromotedSlot = readySlot;
      const adoptMap: image.PixelMap | undefined = readySlot === 0
        ? (this.swipeSlot0HasCover ? this.swipeSlot0PixelMap : undefined)
        : (this.swipeSlot1HasCover ? this.swipeSlot1PixelMap : undefined);
      this.hasCover = adoptMap !== undefined;
      this.pixelMap = adoptMap;
      this.currentPath = targetPath;
      this.upgradePending = false;
      if (targetPath.length === 0) {
        this.loadDefaultArtwork();
        this.coverLoadGuard.reset();
      } else {
        this.coverLoadGuard.markLoaded(targetPath);
      }
    } else {
      this.swipePromotedSlot = -1;
      this.promoteSwipeTargetFromCacheOrLoad(targetPath);
    }
    // 目标图已提升为底层封面：基底层直接使用 pixelMap，不再被拖动基线覆盖，
    // 父级随后清空拖动状态时基底层不换源/不换分支。
    this.swipeBasePromoted = true;
    this.scheduleSwipeCommitConsumed();
    return true;
  }

  /** 提升后的底层封面先在新偏移渲染至少一帧，再通知父级复位跟手状态。 */
  private scheduleSwipeCommitConsumed(): void {
    if (this.swipeConsumeTimer >= 0) {
      return;
    }
    this.swipeConsumeTimer = setTimeout(() => {
      this.swipeConsumeTimer = -1;
      this.onSwipeCommitConsumed();
    }, SWIPE_COMMIT_CONSUME_SETTLE_MS);
  }

  private promoteSwipeTargetFromCacheOrLoad(targetPath: string): void {
    this.pixelMap = undefined;
    this.hasCover = false;
    this.currentPath = '';
    this.upgradePending = false;
    if (targetPath.length === 0) {
      this.loadDefaultArtwork();
      this.coverLoadGuard.reset();
      return;
    }
    const access = getCoverAccess();
    const targetSize: number = this.targetSize();
    if (access !== undefined) {
      const hit: CoverCacheHit | undefined = access.getCachedCoverHit(targetPath, targetSize);
      if (hit !== undefined && hit.pixelMap !== undefined) {
        this.pixelMap = hit.pixelMap;
        this.hasCover = true;
        this.currentPath = targetPath;
        this.upgradePending = hit.size < targetSize;
        if (!this.upgradePending) {
          this.coverLoadGuard.markLoaded(targetPath);
          return;
        }
      }
    }
    this.load();
  }

  private targetSize(): number {
    const decodeSize: number = this.decodeDimension > 0 ? this.decodeDimension : this.dimension;
    const physical: number = this.getUIContext().vp2px(decodeSize);
    return quantizeCoverDecodeSize(Math.ceil(physical));
  }

  private async load(): Promise<void> {
    const path: string = this.path;
    if (path.length === 0) {
      this.coverLoadGuard.begin();
      if (this.hasCover) {
        this.hasCover = false;
        this.pixelMap = undefined;
        this.coverLoadGuard.reset();
      }
      this.currentPath = '';
      this.upgradePending = false;
      return;
    }
    // 路径未变化时不重建，避免其它歌曲封面下载完成时列表整体闪烁
    if (this.coverLoadGuard.isLoaded(path) && this.hasCover) {
      this.currentPath = path;
      this.upgradePending = false;
      return;
    }
    const access = getCoverAccess();
    if (access === undefined) {
      return;
    }
    const targetSize: number = this.targetSize();
    const priority: number = this.upgradePending ? COVER_PRIORITY_UPGRADE : COVER_PRIORITY_VISIBLE;
    this.upgradePending = false;
    const token: number = this.coverLoadGuard.begin();
    const pixelMap: image.PixelMap | undefined =
      await access.acquireCover(path, targetSize, this.ownerId, priority);
    if (!this.coverLoadGuard.isCurrent(token) || this.path !== path) {
      return;
    }
    if (pixelMap === undefined) {
      if (!this.coverLoadGuard.isLoaded(path)) {
        this.hasCover = false;
        this.pixelMap = undefined;
        this.coverLoadGuard.reset();
      }
      this.currentPath = path;
      return;
    }
    const hadCover: boolean = this.hasCover;
    this.pixelMap = pixelMap;
    this.hasCover = true;
    this.coverLoadGuard.markLoaded(path);
    this.currentPath = path;
    if (!hadCover && !this.slideOnPathChange && this.revealAnimation) {
      // 首次出现时 1.04 -> 1 收进来，和背景淡入保持同一节奏
      this.coverScale = Theme.REVEAL_SCALE;
      this.getUIContext().animateTo({ duration: Theme.D_TRANSITION, curve: Theme.EASE }, () => {
        this.coverScale = 1;
      });
    }
  }

  /** 布局切换会重建 CoverArt：先用同一路径已有的内存封面，避免首帧闪默认图。 */
  private applyCachedCover(): void {
    if (this.path.length === 0) {
      this.upgradePending = false;
      return;
    }
    const access = getCoverAccess();
    if (access === undefined) {
      this.upgradePending = false;
      return;
    }
    const targetSize: number = this.targetSize();
    const hit: CoverCacheHit | undefined = access.getCachedCoverHit(this.path, targetSize);
    if (hit === undefined || hit.pixelMap === undefined) {
      this.upgradePending = false;
      return;
    }
    this.pixelMap = hit.pixelMap;
    this.hasCover = true;
    this.coverScale = 1;
    // 缓存尺寸足够时直接短路 load()；不足时先显示缓存图，再低优先级升级。
    this.upgradePending = hit.size < targetSize;
    if (!this.upgradePending) {
      this.coverLoadGuard.markLoaded(this.path);
    }
  }

  /** 默认封面由代码生成；生成中先显示纯黑，生成后替换占位层。 */
  private async loadDefaultArtwork(): Promise<void> {
    if (this.defaultArtwork !== undefined) {
      return;
    }
    const access = getCoverAccess();
    const pixelMap: image.PixelMap | undefined = access !== undefined
      ? await access.loadDefaultArtwork() : undefined;
    if (pixelMap !== undefined && this.defaultArtwork === undefined) {
      this.defaultArtwork = pixelMap;
    }
  }

  /** 无封面时显示默认占位图，挂载时同样做 1.04 -> 1 的收束动效。 */
  private revealPlaceholder(): void {
    if (this.path.length > 0) {
      return;
    }
    this.coverScale = Theme.REVEAL_SCALE;
    this.getUIContext().animateTo({ duration: Theme.D_TRANSITION, curve: Theme.EASE }, () => {
      this.coverScale = 1;
    });
  }

  private slideDistance(): number {
    return this.dimension;
  }

  private baseSlideX(): number {
    if (!this.slideOnPathChange) {
      return 0;
    }
    return -this.slideDir * this.slideProgress * this.slideDistance();
  }

  private nextSlideX(): number {
    if (!this.slideOnPathChange) {
      return 0;
    }
    return this.slideDir * (1 - this.slideProgress) * this.slideDistance();
  }

  private nextLayerVisible(): boolean {
    return this.sliding || this.nextHasCover || this.slideProgress > 0;
  }

  private swipeMode(): boolean {
    return this.swipeDirection !== 0 || this.swipeOffsetX !== 0 || this.swipePreviewPath.length > 0 ||
      this.swipeBaseActive();
  }

  private swipeLayerDirection(): number {
    return this.swipeDirection < 0 ? -1 : 1;
  }

  private baseCoverX(): number {
    if (this.swipeBasePromoted) {
      return 0;
    }
    return this.swipeMode() ? this.swipeOffsetX : this.baseSlideX();
  }

  private swipeNextLayerX(): number {
    return this.swipeOffsetX + this.swipeLayerDirection() * this.slideDistance();
  }

  private async slideToPath(): Promise<void> {
    const targetPath: string = this.path;
    this.clearSlideTimers();
    const token: number = ++this.slideToken;
    this.resetNextLayer();
    if (targetPath === this.currentPath) {
      return;
    }
    if (targetPath.length === 0) {
      this.currentPath = '';
      this.startSlide(token);
      return;
    }
    const access = getCoverAccess();
    const pixelMap: image.PixelMap | undefined = access !== undefined
      ? await access.loadCover(targetPath, this.targetSize()) : undefined;
    if (token !== this.slideToken || this.path !== targetPath) {
      return;
    }
    if (pixelMap !== undefined) {
      this.nextPixelMap = pixelMap;
      this.nextHasCover = true;
      this.nextPath = targetPath;
    }
    this.startSlide(token);
  }

  private startSlide(token: number): void {
    if (token !== this.slideToken) {
      return;
    }
    this.sliding = true;
    this.slideProgress = 0;
    // 先让顶层新图以起始位置完成一次渲染并等待父组件方向同步。
    this.slideStartTimer = setTimeout(() => {
      this.slideStartTimer = -1;
      if (token !== this.slideToken) {
        return;
      }
      const nextDir: number = this.slideDirection < 0 ? -1 : 1;
      if (nextDir !== this.slideDir) {
        // 方向变化时顶层已渲染的 translate 仍是旧方向起始位，需先提交新方向起始帧再动画，
        // 否则首次反向时动画会从旧方向起始位插值到 0。
        this.slideDir = nextDir;
        this.slideProgress = 0;
        this.slideStartTimer = setTimeout(() => {
          this.slideStartTimer = -1;
          if (token !== this.slideToken) {
            return;
          }
          this.animateSlide(token);
        }, SLIDE_START_DELAY_MS);
        return;
      }
      this.slideDir = nextDir;
      this.animateSlide(token);
    }, SLIDE_START_DELAY_MS);
  }

  private animateSlide(token: number): void {
    if (token !== this.slideToken) {
      return;
    }
    this.getUIContext().animateTo({ duration: SLIDE_DURATION_MS, curve: Theme.EASE }, () => {
      this.slideProgress = 1;
    });
    this.slideSettleTimer = setTimeout(() => {
      this.slideSettleTimer = -1;
      if (token !== this.slideToken) {
        return;
      }
      this.pixelMap = this.nextPixelMap;
      this.hasCover = this.nextHasCover;
      this.sliding = false;
      this.coverLoadGuard.markLoaded(this.path);
      this.currentPath = this.path;
      // 新图已提升到底层（当前在屏幕外），保留顶层直到下层渲染完成，
      // 再复位进度并隐藏顶层，避免切换瞬间闪一帧空白。
      this.slideCleanupTimer = setTimeout(() => {
        this.slideCleanupTimer = -1;
        if (token !== this.slideToken) {
          return;
        }
        this.resetNextLayer();
      }, SLIDE_SETTLE_DELAY_MS);
    }, SLIDE_DURATION_MS + SLIDE_SETTLE_DELAY_MS);
  }

  @Builder
  PlaceholderCover() {
    if (this.defaultArtwork !== undefined) {
      Image(this.defaultArtwork)
        .width('100%')
        .height('100%')
        .objectFit(ImageFit.Cover)
        .backgroundColor(Color.Black)
        .draggable(false)
        .hitTestBehavior(HitTestMode.None)
      } else {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(Color.Black)
          .hitTestBehavior(HitTestMode.None)
      }
  }

  @Builder
  BaseCoverLayer() {
    Stack() {
      if (this.hasCover && this.pixelMap !== undefined) {
        Image(this.pixelMap)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
          .scale({ x: this.contentScale, y: this.contentScale })
          .animation({ duration: this.contentScaleAnimMs, curve: Theme.EASE })
          .draggable(false)
          .hitTestBehavior(HitTestMode.None)
      } else {
        this.PlaceholderCover()
      }
    }
    .width('100%')
    .height('100%')
    .translate({ x: this.baseCoverX() })
    .borderRadius(this.slideOnPathChange ? 0 : this.radius)
    .clip(true)
  }

  /** 拖动槽位图层：两槽在整个拖动期驻留，按角色解析结果定位/显隐；居中槽位跨步不换源。 */
  @Builder
  SwipeSlot0Layer() {
    Stack() {
      if (this.swipeSlot0HasCover && this.swipeSlot0PixelMap !== undefined) {
        Image(this.swipeSlot0PixelMap)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
          .scale({ x: this.contentScale, y: this.contentScale })
          .animation({ duration: this.contentScaleAnimMs, curve: Theme.EASE })
          .draggable(false)
          .hitTestBehavior(HitTestMode.None)
      } else {
        this.PlaceholderCover()
      }
    }
    .width('100%')
    .height('100%')
    .translate({ x: this.swipeSlotTranslate(0) })
    .borderRadius(0)
    .clip(true)
    .opacity(this.swipeSlotVisible(0) ? 1 : 0)
  }

  @Builder
  SwipeSlot1Layer() {
    Stack() {
      if (this.swipeSlot1HasCover && this.swipeSlot1PixelMap !== undefined) {
        Image(this.swipeSlot1PixelMap)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
          .scale({ x: this.contentScale, y: this.contentScale })
          .animation({ duration: this.contentScaleAnimMs, curve: Theme.EASE })
          .draggable(false)
          .hitTestBehavior(HitTestMode.None)
      } else {
        this.PlaceholderCover()
      }
    }
    .width('100%')
    .height('100%')
    .translate({ x: this.swipeSlotTranslate(1) })
    .borderRadius(0)
    .clip(true)
    .opacity(this.swipeSlotVisible(1) ? 1 : 0)
  }

  @Builder
  NextCoverLayer() {
    Stack() {
      if (this.nextHasCover && this.nextPixelMap !== undefined) {
        Image(this.nextPixelMap)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
          .scale({ x: this.contentScale, y: this.contentScale })
          .animation({ duration: this.contentScaleAnimMs, curve: Theme.EASE })
          .draggable(false)
          .hitTestBehavior(HitTestMode.None)
      } else {
        this.PlaceholderCover()
      }
    }
    .width('100%')
    .height('100%')
    .translate({ x: this.nextSlideX() })
    .borderRadius(this.slideOnPathChange ? 0 : this.radius)
    .clip(true)
    .opacity(this.nextLayerVisible() ? 1 : 0)
  }

  build() {
    Stack() {
      this.BaseCoverLayer()
      // 跟手切歌期间显示基线/预览双槽层；其它场景由常规推拉层承载自动切歌动画。
      if (this.swipeMode()) {
        this.SwipeSlot0Layer()
        this.SwipeSlot1Layer()
      } else if (this.slideOnPathChange || this.sliding || this.nextHasCover) {
        this.NextCoverLayer()
      }

      // 描边单独覆盖，圆角与图片裁切保持一致
      if (this.showBorder) {
        Column()
          .width('100%')
          .height('100%')
          .borderRadius(this.radius)
          .border({ width: Theme.HAIRLINE_WIDTH, color: Theme.STROKE })
          .hitTestBehavior(HitTestMode.None)
      }
    }
    .width(this.fillParent ? '100%' : this.dimension)
    .height(this.fillParent ? '100%' : this.dimension)
    .borderRadius(this.slideOnPathChange ? this.radius : 0)
    .clip(this.slideOnPathChange)
    .scale({ x: this.coverScale, y: this.coverScale })
    // 封面只负责显示；点击/长按交给父级歌曲行/卡片处理。
    .hitTestBehavior(HitTestMode.None)
    .onAppear(() => {
      if (this.revealAnimation) {
        this.revealPlaceholder();
      }
    })
  }
}
