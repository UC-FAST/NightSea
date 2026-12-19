import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { Logger } from '../common/Logger';
import { formatDuration } from '../model/Song';

const SLIDER_HEIGHT: number = 28;
const TRACK_THICKNESS: number = 8;
/** 强调态轨道厚度：以纵向中心为基准上下对称增粗。 */
const TRACK_THICKNESS_ACTIVE: number = 12;
/** 轨道圆角取最大厚度的一半：8vp/12vp 两种厚度都能得到标准胶囊。 */
const TRACK_RADIUS: number = TRACK_THICKNESS_ACTIVE / 2;
const TRACK_ANIM_MS: number = 160;
const HIT_EXPAND_Y: number = 8;
const SEEK_COMMIT_GUARD_MS: number = 300;

/**
 * 播放进度条：官方 Slider（SliderStyle.NONE 无手柄）直接绘制轨道，
 * 支持已播放/未播放颜色、轨道粗细与圆角；拖动期间只更新本地值，松手时才 seek。
 */
@ComponentV2
export struct ProgressBar {
  @Param positionMs: number = 0;
  @Param durationMs: number = 0;
  @Event onSeekStart: () => void = () => {
  };
  @Event onSeek: (timeMs: number) => void = () => {
  };
  @Event onSeekPreview: (timeMs: number) => void = () => {
  };
  /** 强调态（按住或拖动中），用于同步下方时间文字的高亮与字号。 */
  @Event onActiveChange: (active: boolean) => void = () => {
  };
  @Local private dragging: boolean = false;
  @Local private dragValue: number = 0;
  @Local private active: boolean = false;
  private lastCommitAt: number = 0;

  private setActive(next: boolean): void {
    if (this.active === next) {
      return;
    }
    this.active = next;
    this.onActiveChange(next);
  }

  private holdActive(): void {
    this.setActive(true);
  }

  private releaseActive(): void {
    this.setActive(false);
  }

  private commitSeek(value: number): void {
    const now: number = Date.now();
    if (now - this.lastCommitAt < SEEK_COMMIT_GUARD_MS) {
      Logger.info('Seek', `seek ui duplicate ignored value=${value}`);
      return;
    }
    this.lastCommitAt = now;
    this.dragging = false;
    this.dragValue = value;
    this.releaseActive();
    this.onSeek(value);
    this.onSeekPreview(-1);
    Logger.info('Seek', `seek ui commit value=${value}`);
  }

  private maxValue(): number {
    return this.durationMs > 0 ? this.durationMs : 1;
  }

  private sliderValue(): number {
    const value: number = this.dragging ? this.dragValue : this.positionMs;
    return Math.max(0, Math.min(this.maxValue(), value));
  }

  private trackThickness(): number {
    return this.active ? TRACK_THICKNESS_ACTIVE : TRACK_THICKNESS;
  }

  build() {
    Slider({
      value: this.sliderValue(),
      min: 0,
      max: this.maxValue(),
      style: SliderStyle.NONE
    })
      .width('100%')
      .height(SLIDER_HEIGHT)
      .trackColor(Theme.TRACK_UNPLAYED)
      .selectedColor(Theme.ACCENT)
      .trackThickness(this.trackThickness())
      .trackBorderRadius(TRACK_RADIUS)
      .selectedBorderRadius(TRACK_RADIUS)
      // 非交互状态下进度每 200ms 离散更新，仅在强调态变化时启用轨道厚度动画。
      .animation({ duration: this.active ? TRACK_ANIM_MS : 0, curve: Theme.EASE })
      .accessibilityText(I18n.t('playback_progress'))
      .accessibilityDescription(I18n.t('playback_progress_a11y',
        formatDuration(this.positionMs), formatDuration(this.durationMs)))
      .responseRegion({ x: 0, y: -HIT_EXPAND_Y, width: '100%', height: Theme.HIT_SIZE_LARGE })
      .onTouch((event: TouchEvent) => {
        if (event.type === TouchType.Down) {
          this.holdActive();
        } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
          this.releaseActive();
        }
      })
      .onChange((value: number, mode: SliderChangeMode) => {
        if (mode === SliderChangeMode.Begin) {
          this.dragging = true;
          this.dragValue = value;
          this.lastCommitAt = 0;
          this.holdActive();
          this.onSeekStart();
          this.onSeekPreview(value);
        } else if (mode === SliderChangeMode.Moving) {
          this.dragging = true;
          this.dragValue = value;
          this.holdActive();
          this.onSeekPreview(value);
        } else if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
          this.commitSeek(value);
        }
      })
  }
}
