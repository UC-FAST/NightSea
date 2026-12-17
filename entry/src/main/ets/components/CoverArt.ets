import { image } from '@kit.ImageKit';
import { Theme } from '../common/Theme';
import { CoverCacheHit, getCoverAccess } from '../common/CoverAccess';
import { CoverLoader } from '../common/CoverLoader';
import { quantizeCoverDecodeSize } from '../common/CoverSizes';

const FADE_SETTLE_DELAY_MS: number = 20;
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
  @Param fadeOnPathChange: boolean = false;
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
  @Local private nextOpacity: number = 0;
  @Local private fading: boolean = false;
  private coverLoader: CoverLoader = new CoverLoader();
  private fadeToken: number = 0;
  private currentPath: string = '';
  private loadTimer: number = -1;
  private ownerId: number = nextCoverOwnerId++;
  private upgradePending: boolean = false;

  aboutToAppear(): void {
    this.adoptLoadedDefaultArtwork();
    this.loadDefaultArtwork();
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
    return !this.fadeOnPathChange && this.path.length > 0 && this.hasCover &&
      !this.upgradePending && this.coverLoader.isLoaded(this.path);
  }

  aboutToDisappear(): void {
    this.cancelScheduledLoad();
    this.releaseCoverOwner();
    // 使仍在解码的旧请求失效，避免已离开的行使 @State 回写。
    this.coverLoader.begin();
    this.fadeToken++;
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

  @Monitor('path')
  onPathChanged(mon?: IMonitor): void {
    this.releaseCoverOwner();
    if (!this.fadeOnPathChange) {
      if (this.clearOnPathChange) {
        this.hasCover = false;
        this.pixelMap = undefined;
        this.coverLoader.reset();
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
    this.crossfadeToPath();
  }

  @Monitor('version')
  onVersionChanged(mon?: IMonitor): void {
    if (this.fadeOnPathChange) {
      return;
    }
    if (this.isSatisfiedFromCache()) {
      return;
    }
    this.scheduleLoad();
  }

  private targetSize(): number {
    const decodeSize: number = this.decodeDimension > 0 ? this.decodeDimension : this.dimension;
    const physical: number = this.getUIContext().vp2px(decodeSize);
    return quantizeCoverDecodeSize(Math.ceil(physical));
  }

  private async load(): Promise<void> {
    const path: string = this.path;
    if (path.length === 0) {
      this.coverLoader.begin();
      if (this.hasCover) {
        this.hasCover = false;
        this.pixelMap = undefined;
        this.coverLoader.reset();
      }
      this.currentPath = '';
      this.upgradePending = false;
      return;
    }
    // 路径未变化时不重建，避免其它歌曲封面下载完成时列表整体闪烁
    if (this.coverLoader.isLoaded(path) && this.hasCover) {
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
    const token: number = this.coverLoader.begin();
    const pixelMap: image.PixelMap | undefined =
      await access.acquireCover(path, targetSize, this.ownerId, priority);
    if (!this.coverLoader.isCurrent(token) || this.path !== path) {
      return;
    }
    if (pixelMap === undefined) {
      if (!this.coverLoader.isLoaded(path)) {
        this.hasCover = false;
        this.pixelMap = undefined;
        this.coverLoader.reset();
      }
      this.currentPath = path;
      return;
    }
    const hadCover: boolean = this.hasCover;
    this.pixelMap = pixelMap;
    this.hasCover = true;
    this.coverLoader.markLoaded(path);
    this.currentPath = path;
    if (!hadCover && !this.fadeOnPathChange && this.revealAnimation) {
      // 首次出现时 1.04 -> 1 收进来，和背景淡入保持同一节奏
      this.coverScale = Theme.REVEAL_SCALE;
      this.getUIContext().animateTo({ duration: Theme.D_TRANSITION, curve: Theme.EASE }, () => {
        this.coverScale = 1;
      });
    }
  }

  /** 布局切换会重建 CoverArt：先用同一路径已有的内存封面，避免首帧闪默认图。 */
  private applyCachedCover(): void {
    if (this.path.length === 0 || this.fadeOnPathChange) {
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
      this.coverLoader.markLoaded(this.path);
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

  private async crossfadeToPath(): Promise<void> {
    const targetPath: string = this.path;
    if (targetPath === this.currentPath) {
      return;
    }
    const token: number = ++this.fadeToken;
    this.fading = false;
    this.nextOpacity = 0;
    this.nextPixelMap = undefined;
    this.nextHasCover = false;
    if (targetPath.length === 0) {
      this.currentPath = '';
      this.startFade(token);
      return;
    }
    const access = getCoverAccess();
    const pixelMap: image.PixelMap | undefined = access !== undefined
      ? await access.loadCover(targetPath, this.targetSize()) : undefined;
    if (token !== this.fadeToken || this.path !== targetPath) {
      return;
    }
    if (pixelMap !== undefined) {
      this.nextPixelMap = pixelMap;
      this.nextHasCover = true;
    }
    this.startFade(token);
  }

  private startFade(token: number): void {
    if (token !== this.fadeToken || this.fading) {
      return;
    }
    this.fading = true;
    this.nextOpacity = 0;
    this.getUIContext().animateTo({ duration: Theme.D_COVER_FADE, curve: Theme.EASE }, () => {
      this.nextOpacity = 1;
    });
    setTimeout(() => {
      if (token !== this.fadeToken) {
        return;
      }
      this.pixelMap = this.nextPixelMap;
      this.hasCover = this.nextHasCover;
      // 保留顶层新封面直到下一次切歌：先让底层完成新图渲染，
      // 避免在动画结束瞬间同时撤掉顶层导致闪一帧占位。
      this.fading = false;
      this.coverLoader.markLoaded(this.path);
      this.currentPath = this.path;
      if (!this.nextHasCover) {
        this.nextPixelMap = undefined;
        this.nextOpacity = 0;
      }
    }, Theme.D_COVER_FADE + FADE_SETTLE_DELAY_MS);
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
    .borderRadius(this.radius)
    .clip(true)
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
    .borderRadius(this.radius)
    .clip(true)
    .opacity(this.nextOpacity)
  }

  build() {
    Stack() {
      this.BaseCoverLayer()
      // 仅在过渡中或持有真实新封面时挂载，避免透明状态下多一层默认封面。
      if (this.fading || (this.nextOpacity > 0 && this.nextHasCover)) {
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
