import { Theme } from '../common/Theme';

/** 通用环形进度：与迷你播放器保持同一视觉规格。 */
@ComponentV2
export struct RingProgress {
  @Param value: number = 0;
  @Param total: number = 1;
  @Param ringSize: number = 0;
  @Param strokeWidth: number = 2;
  @Param trackColor: string = Theme.TRACK_UNPLAYED;

  build() {
    Progress({
      value: Math.max(0, this.value),
      total: this.total > 0 ? this.total : 1,
      type: ProgressType.Ring
    })
      .width(this.ringSize)
      .height(this.ringSize)
      .color(Theme.ACCENT)
      .backgroundColor(this.trackColor)
      .style({ strokeWidth: this.strokeWidth, enableSmoothEffect: true })
      .hitTestBehavior(HitTestMode.None)
  }
}
