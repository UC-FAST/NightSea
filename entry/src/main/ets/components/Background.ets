import { image } from '@kit.ImageKit';
import { Theme } from '../common/Theme';
import { VisualLevel } from '../common/VisualLevel';
import { Song } from '../model/Song';
import { getCoverAccess } from '../common/CoverAccess';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';
import { CoverLoader } from '../common/CoverLoader';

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
const BACKGROUND_FADE_PHASE_MS: number = 50;
const BACKGROUND_FADE_GAP_MS: number = 16;

/**
 * 四页共用背景，只渲染一次。
 *
 * 三层结构（缺一不可）：
 * 1) 当前封面 blur 64 + 灰度 + 40% 不透明度，84% 高度处淡出；
 * 2) 左上 / 右下两团径向蓝光，半径约屏宽 1.2 倍；
 * 3) 竖向暗遮罩，底部沉回 Theme.BG_BASE，保证文字对比度。
 * 切歌时只淡入新封面（450ms），蓝光与暗遮罩不重建。
 */
@ComponentV2
export struct Background {
  @Require @Param vm: PlayerViewModel;
  @Param songId: string = '';
  @Param coverVersion: number = 0;
  /** 父层运行时选中歌曲版本：songId 参数可能不会自行刷新，读取该版本强制重载背景。 */
  @Param uiVersion: number = 0;
  @Local private pixelMap: image.PixelMap | undefined = undefined;
  @Local private hasCover: boolean = false;
  @Local private coverOpacity: number = Theme.BG_COVER_OPACITY;
  @Local private currentOpacity: number = 1;
  private pendingPixelMap: image.PixelMap | undefined = undefined;
  private coverLoader: CoverLoader = new CoverLoader();
  private fadeToken: number = 0;
  private fadeTimer: number = -1;

  aboutToAppear(): void {
    this.loadCover(false);
  }

  aboutToDisappear(): void {
    this.cancelFade();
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
    const song: Song | undefined = this.findSong();
    const token: number = this.coverLoader.begin();
    if (song === undefined) {
      if (songChanged) {
        this.clearCover();
      }
      return;
    }
    const useDefaultArtwork: boolean = song.coverPath.length === 0;
    const path: string = useDefaultArtwork ? DEFAULT_ARTWORK_PATH : song.coverPath;
    // 同一封面切歌：复用当前背景，不重新解码、不播放淡出/淡入。
    // 有未完成过渡时继续走原逻辑，避免 loadedPath 已先行更新导致显示旧图。
    if (songChanged && this.hasCover && this.pixelMap !== undefined &&
      this.fadeTimer < 0 && this.pendingPixelMap === undefined &&
      this.coverLoader.isLoaded(path)) {
      this.currentOpacity = 1;
      this.coverOpacity = Theme.BG_COVER_OPACITY;
      return;
    }
    // 其它歌曲的封面下载完成也会触发 coverVersion，此时不重建当前背景
    if (!songChanged && this.hasCover && this.coverLoader.isLoaded(path)) {
      return;
    }
    const access = getCoverAccess();
    let pixelMap: image.PixelMap | undefined = undefined;
    if (access !== undefined) {
      pixelMap = useDefaultArtwork ? await access.loadDefaultArtwork() : await access.loadCover(path);
    }
    if (!this.coverLoader.isCurrent(token) || this.songId !== song.id) {
      return;
    }
    if (pixelMap === undefined) {
      if (songChanged) {
        this.clearCover();
      }
      return;
    }
    const hadCover: boolean = this.hasCover && this.pixelMap !== undefined;
    this.coverLoader.markLoaded(path);
    if (!songChanged && hadCover) {
      // 同一首歌封面补全（如在线封面下载完成）：直接替换，不重置透明度
      this.cancelFade();
      this.pixelMap = pixelMap;
      this.hasCover = true;
      this.coverOpacity = Theme.BG_COVER_OPACITY;
      this.currentOpacity = 1;
      return;
    }
    if (hadCover) {
      // 切歌：旧图先淡出，完全透明后再换图淡入。
      this.startSequentialCoverFade(pixelMap, token);
      return;
    }
    this.cancelFade();
    this.pixelMap = pixelMap;
    this.hasCover = true;
    this.currentOpacity = 1;
    this.coverOpacity = 0;
    this.getUIContext().animateTo({ duration: Theme.D_TRANSITION, curve: Theme.EASE }, () => {
      this.coverOpacity = Theme.BG_COVER_OPACITY;
    });
  }

  private startSequentialCoverFade(pixelMap: image.PixelMap, token: number): void {
    this.cancelFade();
    const fadeToken: number = this.fadeToken;
    this.pendingPixelMap = pixelMap;
    this.getUIContext().animateTo({ duration: BACKGROUND_FADE_PHASE_MS, curve: Theme.EASE }, () => {
      this.currentOpacity = 0;
    });
    this.fadeTimer = setTimeout(() => {
      this.fadeTimer = -1;
      if (fadeToken !== this.fadeToken || !this.coverLoader.isCurrent(token)) {
        return;
      }
      this.pixelMap = this.pendingPixelMap;
      this.hasCover = true;
      this.currentOpacity = 0;
      this.pendingPixelMap = undefined;
      this.fadeTimer = setTimeout(() => {
        this.fadeTimer = -1;
        if (fadeToken !== this.fadeToken || !this.coverLoader.isCurrent(token)) {
          return;
        }
        this.getUIContext().animateTo({ duration: BACKGROUND_FADE_PHASE_MS, curve: Theme.EASE }, () => {
          this.currentOpacity = 1;
        });
      }, BACKGROUND_FADE_GAP_MS);
    }, BACKGROUND_FADE_PHASE_MS + BACKGROUND_FADE_GAP_MS);
  }

  private cancelFade(): void {
    this.fadeToken++;
    if (this.fadeTimer >= 0) {
      clearTimeout(this.fadeTimer);
      this.fadeTimer = -1;
    }
    this.pendingPixelMap = undefined;
  }

  private clearCover(): void {
    this.cancelFade();
    this.hasCover = false;
    this.pixelMap = undefined;
    this.coverOpacity = Theme.BG_COVER_OPACITY;
    this.currentOpacity = 1;
    this.coverLoader.reset();
  }

  private findSong(): Song | undefined {
    return this.vm.songById(this.songId);
  }

  build() {
    Stack() {
      if (Theme.isDark) {
        Stack() {
          if (this.hasCover && this.pixelMap !== undefined) {
            Image(this.pixelMap)
              .width('100%')
              .height('100%')
              .objectFit(ImageFit.Cover)
              .blur(VisualLevel.backgroundBlur())
              .scale({ x: COVER_BLUR_SCALE, y: COVER_BLUR_SCALE })
              .opacity(this.currentOpacity)
          }
        }
        .width('100%')
        .height('100%')
        // 先淡出旧图，再换图淡入；整体透明度仍只作用一次。
        .opacity(this.coverOpacity)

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
