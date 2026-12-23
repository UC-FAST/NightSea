import { image } from '@kit.ImageKit';
import { Theme } from '../common/Theme';
import { VisualLevel } from '../common/VisualLevel';
import { Song } from '../model/Song';
import { getCoverAccess } from '../common/CoverAccess';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';
import { CoverLoadGuard } from '../common/CoverLoadGuard';
import { BACKGROUND_COVER_SATURATION } from '../common/BackgroundSaturation';

const COVER_BLUR_SCALE: number = 1.18;
/** 无封面歌曲使用默认封面作为背景时的缓存标识，避免与真实封面路径冲突。 */
const DEFAULT_ARTWORK_PATH: string = '__default_artwork__';
const COVER_FADE_START: number = 0.60;
const COVER_FADE_END: number = 0.84;
const HIGHLIGHT_HEIGHT: string = '45%';
const TOP_SHADE_HEIGHT: string = '36%';
const GRADIENT_ANGLE_VERTICAL: number = 180;
const TOP_SHADE_MID_STOP: number = 0.22;
const VEIL_MID_STOP: number = 0.38;
const VEIL_DEEP_STOP: number = 0.68;
/** onFinish 未触发时的兜底收尾余量：略晚于动画时长，避免提前截断末尾。 */
const BACKGROUND_FINISH_FALLBACK_MS: number = 100;
/** 先让起始状态渲染一帧，再启动显式动画，避免新挂载图层的过渡被当帧渲染吞掉。 */
const BACKGROUND_ANIMATION_START_DELAY_MS: number = 0;
/** 关闭系统自适应降级，避免动画负载变化时模糊质量在动画末尾来回切换造成清晰度跳变。 */
const BACKGROUND_BLUR_SYS_OPTIONS: SystemAdaptiveOptions = { disableSystemAdaptation: true };

/**
 * 四页共用背景，只渲染一次。
 *
 * 三层结构（缺一不可）：
 * 1) 当前封面降饱和 + 模糊 + Theme.BG_COVER_OPACITY 不透明度，84% 高度处淡出；
 * 2) 左上 / 右下两团径向蓝光，半径约屏宽 1.2 倍；
 * 3) 竖向暗遮罩，底部沉回 Theme.BG_BASE，保证文字对比度。
 * 切歌时 A/B 两个固定图层槽交替：旧槽淡出、另一槽 450ms 淡入，结束后只切换当前层指针
 * 并清理已完全透明的旧槽，不改动可见层的图片源；蓝光与暗遮罩不重建，同封面切歌不播放动画。
 */
@ComponentV2
export struct Background {
  @Require @Param vm: PlayerViewModel;
  @Param songId: string = '';
  @Param coverVersion: number = 0;
  /** 父层运行时选中歌曲版本：songId 参数可能不会自行刷新，读取该版本强制重载背景。 */
  @Param uiVersion: number = 0;
  @Local private layerAPixelMap: image.PixelMap | undefined = undefined;
  @Local private layerAOpacity: number = 0;
  @Local private layerBPixelMap: image.PixelMap | undefined = undefined;
  @Local private layerBOpacity: number = 0;
  @Local private fading: boolean = false;
  /** 当前可见层：0 = A 槽，1 = B 槽。 */
  private activeLayer: number = 0;
  private currentPath: string = '';
  private nextPath: string = '';
  private coverLoadGuard: CoverLoadGuard = new CoverLoadGuard();
  private fadeToken: number = 0;
  private startTimer: number = -1;
  private fadeTimer: number = -1;

  aboutToAppear(): void {
    this.loadCover(false);
  }

  aboutToDisappear(): void {
    this.cancelTransition();
    this.coverLoadGuard.begin();
  }

  @Monitor('songId')
  onSongChanged(mon?: IMonitor): void {
    this.loadCover(true);
  }

  @Monitor('coverVersion')
  onCoverVersionChanged(mon?: IMonitor): void {
    this.loadCover(false);
  }

  @Monitor('uiVersion')
  onCoverReloadRequested(mon?: IMonitor): void {
    this.loadCover(true);
  }

  /** songChanged 为 true 时按切歌处理；否则仅在当前歌曲封面路径变化时重载。 */
  private async loadCover(songChanged: boolean): Promise<void> {
    // 浅色模式使用纯色背景，不需要解码/模糊封面。
    if (!Theme.isDark) {
      return;
    }
    const token: number = this.coverLoadGuard.begin();
    const song: Song | undefined = this.findSong();
    if (song === undefined) {
      if (songChanged) {
        this.clearCover();
      }
      return;
    }
    const useDefaultArtwork: boolean = song.coverPath.length === 0;
    const path: string = useDefaultArtwork ? DEFAULT_ARTWORK_PATH : song.coverPath;
    // 目标封面已是当前显示层：同封面切歌不播放动画；若正在过渡到其它封面则取消过渡回到该层。
    if (this.hasActiveCover() && this.currentPath === path) {
      this.cancelTransition();
      return;
    }
    // 目标封面已在过渡中（如 songId 与 uiVersion 连续触发）：不重启动画。
    if (this.fading && this.nextPath === path) {
      return;
    }
    const access = getCoverAccess();
    let pixelMap: image.PixelMap | undefined = undefined;
    if (access !== undefined) {
      pixelMap = useDefaultArtwork ? await access.loadDefaultArtwork() : await access.loadCover(path);
    }
    if (!this.coverLoadGuard.isCurrent(token) || this.songId !== song.id) {
      return;
    }
    if (pixelMap === undefined) {
      if (songChanged) {
        this.clearCover();
      }
      return;
    }
    if (!this.hasActiveCover()) {
      this.startInitialCover(pixelMap, path);
      return;
    }
    // 切歌换封面与当前歌曲封面异步补全都走交叉淡入，避免在可见 Image 上瞬时换源。
    this.startCrossfade(pixelMap, path);
  }

  /** 首次加载：当前槽先以透明渲染一帧，再淡入到目标不透明度。 */
  private startInitialCover(pixelMap: image.PixelMap, path: string): void {
    this.stopTimers();
    this.clearLayer(0);
    this.clearLayer(1);
    this.activeLayer = 0;
    this.nextPath = '';
    this.fading = false;
    this.setLayerMap(0, pixelMap);
    this.setLayerAlpha(0, 0);
    this.currentPath = path;
    const fadeToken: number = this.fadeToken;
    this.startTimer = setTimeout(() => {
      this.startTimer = -1;
      if (fadeToken !== this.fadeToken) {
        return;
      }
      this.getUIContext().animateTo({ duration: Theme.D_TRANSITION, curve: Theme.EASE }, () => {
        this.layerAOpacity = Theme.BG_COVER_OPACITY;
      });
    }, BACKGROUND_ANIMATION_START_DELAY_MS);
  }

  /** 双槽交叉淡入：旧槽淡出、另一槽淡入；结束时仅切换当前层并清理完全透明的旧槽。 */
  private startCrossfade(pixelMap: image.PixelMap, path: string): void {
    if (this.fading) {
      this.cancelTransition();
    }
    const outLayer: number = this.activeLayer;
    const inLayer: number = 1 - outLayer;
    this.stopTimers();
    this.clearLayer(inLayer);
    this.setLayerMap(inLayer, pixelMap);
    this.setLayerAlpha(inLayer, 0);
    // 起始帧让旧槽保持目标不透明度、新槽为 0，下一帧再启动透明度互换动画。
    this.setLayerAlpha(outLayer, Theme.BG_COVER_OPACITY);
    this.nextPath = path;
    this.fading = true;
    const fadeToken: number = this.fadeToken;
    this.startTimer = setTimeout(() => {
      this.startTimer = -1;
      if (fadeToken !== this.fadeToken) {
        return;
      }
      this.fadeTimer = setTimeout(() => {
        this.fadeTimer = -1;
        this.finishCrossfade(fadeToken, outLayer, inLayer);
      }, Theme.D_TRANSITION + BACKGROUND_FINISH_FALLBACK_MS);
      if (outLayer === 0) {
        this.getUIContext().animateTo({
          duration: Theme.D_TRANSITION,
          curve: Theme.EASE,
          onFinish: () => {
            this.finishCrossfade(fadeToken, outLayer, inLayer);
          }
        }, () => {
          this.layerAOpacity = 0;
          this.layerBOpacity = Theme.BG_COVER_OPACITY;
        });
      } else {
        this.getUIContext().animateTo({
          duration: Theme.D_TRANSITION,
          curve: Theme.EASE,
          onFinish: () => {
            this.finishCrossfade(fadeToken, outLayer, inLayer);
          }
        }, () => {
          this.layerBOpacity = 0;
          this.layerAOpacity = Theme.BG_COVER_OPACITY;
        });
      }
    }, BACKGROUND_ANIMATION_START_DELAY_MS);
  }

  /** 交叉淡入收尾：动画结束后切换当前层并清理已完全透明的旧槽，且只生效一次。 */
  private finishCrossfade(fadeToken: number, outLayer: number, inLayer: number): void {
    if (fadeToken !== this.fadeToken) {
      return;
    }
    this.fadeToken++;
    if (this.fadeTimer >= 0) {
      clearTimeout(this.fadeTimer);
      this.fadeTimer = -1;
    }
    this.activeLayer = inLayer;
    this.currentPath = this.nextPath;
    this.nextPath = '';
    this.fading = false;
    // 可见新层保持原位不动，仅清理 opacity 已为 0 的旧槽并释放旧图引用。
    this.clearLayer(outLayer);
  }

  private layerMap(layer: number): image.PixelMap | undefined {
    return layer === 0 ? this.layerAPixelMap : this.layerBPixelMap;
  }

  private setLayerMap(layer: number, pixelMap: image.PixelMap | undefined): void {
    if (layer === 0) {
      this.layerAPixelMap = pixelMap;
    } else {
      this.layerBPixelMap = pixelMap;
    }
  }

  private setLayerAlpha(layer: number, opacity: number): void {
    if (layer === 0) {
      this.layerAOpacity = opacity;
    } else {
      this.layerBOpacity = opacity;
    }
  }

  private clearLayer(layer: number): void {
    this.setLayerMap(layer, undefined);
    this.setLayerAlpha(layer, 0);
  }

  private hasActiveCover(): boolean {
    return this.layerMap(this.activeLayer) !== undefined;
  }

  private stopTimers(): void {
    this.fadeToken++;
    if (this.startTimer >= 0) {
      clearTimeout(this.startTimer);
      this.startTimer = -1;
    }
    if (this.fadeTimer >= 0) {
      clearTimeout(this.fadeTimer);
      this.fadeTimer = -1;
    }
  }

  private cancelTransition(): void {
    this.stopTimers();
    if (this.fading) {
      this.setLayerAlpha(this.activeLayer, Theme.BG_COVER_OPACITY);
      this.nextPath = '';
      this.fading = false;
    }
    this.clearLayer(1 - this.activeLayer);
  }

  private clearCover(): void {
    this.stopTimers();
    this.clearLayer(0);
    this.clearLayer(1);
    this.activeLayer = 0;
    this.currentPath = '';
    this.nextPath = '';
    this.fading = false;
    this.coverLoadGuard.begin();
  }

  private findSong(): Song | undefined {
    return this.vm.songById(this.songId);
  }

  build() {
    Stack() {
      if (Theme.isDark) {
        // 降饱和、模糊与放大固定在公共外层，A/B 只切换透明度，滤镜节点持续存在不随切歌重建。
        Stack() {
          // 固定 A/B 双槽位，透明度直接作用在图片上。
          Stack() {
            if (this.layerAPixelMap !== undefined) {
              Image(this.layerAPixelMap)
                .width('100%')
                .height('100%')
                .objectFit(ImageFit.Cover)
                .opacity(this.layerAOpacity)
            }
          }
          .width('100%')
          .height('100%')

          Stack() {
            if (this.layerBPixelMap !== undefined) {
              Image(this.layerBPixelMap)
                .width('100%')
                .height('100%')
                .objectFit(ImageFit.Cover)
                .opacity(this.layerBOpacity)
            }
          }
          .width('100%')
          .height('100%')
        }
        .width('100%')
        .height('100%')
        .blur(VisualLevel.backgroundBlur(), undefined, BACKGROUND_BLUR_SYS_OPTIONS)
        .saturate(BACKGROUND_COVER_SATURATION)
        .scale({ x: COVER_BLUR_SCALE, y: COVER_BLUR_SCALE })

        // 封面竖向遮罩：只做轻微压暗，让模糊封面一直延伸到屏幕底部，避免底部出现纯黑色块
        Column()
          .width('100%')
          .height('100%')
          .linearGradient({
            angle: GRADIENT_ANGLE_VERTICAL,
            colors: [
              [Theme.TRANSPARENT, 0.0],
              [Theme.TRANSPARENT, COVER_FADE_START],
              [Theme.BG_VEIL_2, COVER_FADE_END],
              [Theme.BG_VEIL_2, 1.0]
            ]
          })

        // 顶部柔光，让毛玻璃有轻微的高光层次
        Column()
          .width('100%')
          .height(HIGHLIGHT_HEIGHT)
          .linearGradient({
            angle: GRADIENT_ANGLE_VERTICAL,
            colors: [[Theme.BG_HIGHLIGHT, 0.0], [Theme.TRANSPARENT, 1.0]]
          })
          .position({ x: 0, y: 0 })

        // 顶部压暗，保证标题与按钮在亮色封面上依然清晰
        Column()
          .width('100%')
          .height(TOP_SHADE_HEIGHT)
          .linearGradient({
            angle: GRADIENT_ANGLE_VERTICAL,
            colors: [
              [Theme.BG_TOP_STRONG, 0.0],
              [Theme.BG_TOP_SOFT, TOP_SHADE_MID_STOP],
              [Theme.TRANSPARENT, 1.0]
            ]
          })
          .position({ x: 0, y: 0 })

        // 中性暗遮罩：底部保留封面色，只压暗不再沉成纯黑
        Column()
          .width('100%')
          .height('100%')
          .linearGradient({
            angle: GRADIENT_ANGLE_VERTICAL,
            colors: [
              [Theme.BG_VEIL_1, 0.0],
              [Theme.BG_VEIL_2, VEIL_MID_STOP],
              [Theme.BG_VEIL_3, VEIL_DEEP_STOP],
              [Theme.MASK_52, 1.0]
            ]
          })
      } else {
        // 浅色：干净的浅灰白底，不铺封面模糊图。
        Column()
          .width('100%')
          .height('100%')
          .linearGradient({
            angle: GRADIENT_ANGLE_VERTICAL,
            colors: [
              [Theme.BG_ELEV, 0.0],
              [Theme.BG_BASE, 0.55],
              [Theme.BG_BASE, 1.0]
            ]
          })

        // 左上淡绿光晕
        Column()
          .width('100%')
          .height('100%')
          .linearGradient({
            angle: 135,
            colors: [[Theme.BG_GLOW, 0.0], [Theme.TRANSPARENT, 0.42]]
          })

        // 右下淡绿光晕
        Column()
          .width('100%')
          .height('100%')
          .linearGradient({
            angle: 315,
            colors: [[Theme.TRANSPARENT, 0.58], [Theme.BG_GLOW, 1.0]]
          })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.BG_BASE)
    .hitTestBehavior(HitTestMode.None)
    .accessibilityLevel('no-hide-descendants')
  }
}
