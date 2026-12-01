import { Theme } from '../../common/Theme';
import { PlayerViewModel } from '../../viewmodel/PlayerViewModel';

/** 迷你播放器进度圆环：独立 @ObjectLink，避免迷你播放器整体随进度重建。 */
@ComponentV2
export struct MiniProgressRing {
  @Require @Param vm: PlayerViewModel;
  @Param ringSize: number = 0;

  build() {
    Progress({
      value: this.vm.positionMs,
      total: this.vm.durationMs > 0 ? this.vm.durationMs : 1,
      type: ProgressType.Ring
    })
      .width(this.ringSize)
      .height(this.ringSize)
      .color(Theme.ACCENT)
      .backgroundColor(Theme.TRACK_UNPLAYED)
      .style({ strokeWidth: 2, enableSmoothEffect: true })
      .hitTestBehavior(HitTestMode.None)
  }
}
