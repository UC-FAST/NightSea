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

/**
 * 四页共用背景，只渲染一次。
 *
 * 三层结构（缺一不可）：
 * 1) 当前封面 blur 64 + 灰度 + 40% 不透明度，84% 高度处淡出；
 * 2) 左上 / 右下两团径向蓝光，半径约屏宽 1.2 倍；
 * 3) 竖向暗遮罩，底部沉回 Theme.BG_BASE，保证文字对比度。
 * 切歌时只淡入新封面（450ms），蓝光与暗遮罩不重建。
 */
@Component
export struct Background {
  @ObjectLink vm: PlayerViewModel;
  @Prop @Watch('onSongChanged') songId: string = '';
  @Prop @Watch('onCoverVersionChanged') coverVersion: number = 0;
  /** 父层运行时选中歌曲版本：songId 参数可能不会自行刷新，读取该版本强制重载背景。 */
  @Prop @Watch('onCoverReloadRequested') uiVersion: number = 0;
  /** 内部直接订阅封面版本，确保当前歌曲补全封面时背景必定重新读取 coverPath。 */
  @StorageProp('coverVersion') @Watch('onCoverVersionChanged') private coverVersionMirror: number = 0;
  @State private pixelMap: image.PixelMap | undefined = undefined;
  @State private hasCover: boolean = false;
  @State private coverOpacity: number = Theme.BG_COVER_OPACITY;
  private coverLoader: CoverLoader = new CoverLoader();

  aboutToAppear(): void {
    this.loadCover(false);
  }

  onSongChanged(): void {
    this.loadCover(true);
  }

  onCoverVersionChanged(): void {
    this.loadCover(false);
  }

  onCoverReloadRequested(): void {
    this.loadCover(true);
  }

  /** songChanged 为 true 时按切歌处理；否则仅在当前歌曲封面路径变化时重载。 */
  private async loadCover(songChanged: boolean): Promise<void> {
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
    const hadCover: boolean = this.hasCover;
    this.pixelMap = pixelMap;
    this.hasCover = true;
    this.coverLoader.markLoaded(path);
    if (!songChanged && hadCover) {
      // 同一首歌封面补全（如在线封面下载完成）：直接替换，不重置透明度
      this.coverOpacity = Theme.BG_COVER_OPACITY;
      return;
    }
    this.coverOpacity = 0;
    this.getUIContext().animateTo({ duration: Theme.D_TRANSITION, curve: Theme.EASE }, () => {
      this.coverOpacity = Theme.BG_COVER_OPACITY;
    });
  }

  private clearCover(): void {
    this.hasCover = false;
    this.pixelMap = undefined;
    this.coverLoader.reset();
  }

  private findSong(): Song | undefined {
    return this.vm.songById(this.songId);
  }

  build() {
    Stack() {
      if (this.hasCover && this.pixelMap !== undefined) {
        Image(this.pixelMap)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
          .blur(VisualLevel.backgroundBlur())
          .scale({ x: COVER_BLUR_SCALE, y: COVER_BLUR_SCALE })
          .opacity(this.coverOpacity)
      }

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
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.BG_BASE)
    .hitTestBehavior(HitTestMode.None)
  }
}
