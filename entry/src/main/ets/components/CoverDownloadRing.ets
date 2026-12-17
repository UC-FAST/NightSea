import { Theme } from '../common/Theme';
import { Icon } from '../common/Icons';
import { RingProgress } from './RingProgress';

/** 下载/导入中的封面状态：遮罩、loading、环形进度与排队标记。 */
@ComponentV2
export struct CoverDownloadRing {
  @Param coverDimension: number = Theme.ROW_COVER;
  @Param coverRadius: number = Theme.R_CARD;
  /** 0..1；调用方保证仅在下载中传入。 */
  @Param progress: number = 0;
  /** 等待当前下载批次完成。 */
  @Param queued: boolean = false;
  /** 下载完成，正在导入本地曲库。 */
  @Param importing: boolean = false;
  /** 导入结束后的短暂完成反馈：满环 + check。 */
  @Param completed: boolean = false;
  /** 自定义环直径；0 表示等于 coverDimension。环不得超过封面，否则整层覆盖层会偏移。 */
  @Param ringSize: number = 0;
  @Param ringStrokeWidth: number = 2;
  @Param loadingColor: string = Theme.ACCENT;
  @Param ringTrackColor: string = Theme.TRACK_UNPLAYED;
  @Param queuedIconName: string = 'download';

  @Local private ringScale: number = 0.88;

  private loadingSize(): number {
    return this.coverDimension <= 48 ? 18 : 28;
  }

  private checkSize(): number {
    return this.coverDimension <= 48 ? 16 : 26;
  }

  /** 环与遮罩共用封面框：超出封面尺寸会把覆盖层撑出居中框，导致三者整体偏移。 */
  private ringDiameter(): number {
    const requested: number = this.ringSize > 0 ? this.ringSize : this.coverDimension;
    return Math.min(requested, this.coverDimension);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (!this.queued) {
        Column()
          .width(this.coverDimension)
          .height(this.coverDimension)
          .borderRadius(this.coverRadius)
          .backgroundColor(Theme.MASK_52)
          .hitTestBehavior(HitTestMode.None)
          .accessibilityLevel('no')
          .transition(TransitionEffect.OPACITY.animation({ duration: 160, curve: Theme.EASE }))

        if (!this.completed) {
          LoadingProgress()
            .width(this.loadingSize())
            .height(this.loadingSize())
            .color(this.loadingColor)
            .hitTestBehavior(HitTestMode.None)
            .accessibilityLevel('no')
            .transition(TransitionEffect.OPACITY.animation({ duration: 120, curve: Theme.EASE }))
        }
      }

      RingProgress({
        value: this.queued ? 0 : (this.importing || this.completed ? 1 : this.progress),
        total: 1,
        ringSize: this.ringDiameter(),
        strokeWidth: this.ringStrokeWidth,
        color: Theme.ACCENT,
        trackColor: this.ringTrackColor
      })
        .scale({ x: this.ringScale, y: this.ringScale })

      if (this.queued) {
        Icon({
          name: this.queuedIconName,
          iconSize: this.coverDimension <= 48 ? 14 : 24,
          color: Theme.TEXT_2,
          strokeWidth: Theme.ICON_STROKE_THIN
        })
      } else if (this.completed) {
        Row() {
          Icon({
            name: 'check',
            iconSize: this.checkSize(),
            color: Theme.ACCENT,
            strokeWidth: Theme.ICON_STROKE_HEAVY
          })
        }
        .width(this.checkSize())
        .height(this.checkSize())
        .justifyContent(FlexAlign.Center)
        .transition(TransitionEffect.asymmetric(
          TransitionEffect.OPACITY
            .combine(TransitionEffect.scale({ x: 0.6, y: 0.6 }))
            .animation({ duration: 200, curve: Theme.EASE }),
          TransitionEffect.OPACITY
            .combine(TransitionEffect.scale({ x: 0.84, y: 0.84 }))
            .animation({ duration: 140, curve: Theme.EASE })
        ))
      }
    }
    .width(this.coverDimension)
    .height(this.coverDimension)
    .hitTestBehavior(HitTestMode.None)
    .accessibilityLevel('no')
    .onAppear(() => {
      this.getUIContext().animateTo({
        duration: 220,
        curve: Theme.EASE
      }, () => {
        this.ringScale = 1;
      });
    })
  }
}
