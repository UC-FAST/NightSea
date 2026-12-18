import { RingProgress } from '../../components/RingProgress';
import { progressRatio } from '../../common/ProgressRatio';
import { PlayerViewModel } from '../../viewmodel/PlayerViewModel';

/** 迷你播放器进度圆环：独立子组件，避免迷你播放器整体随进度重建。 */
@ComponentV2
export struct MiniProgressRing {
  @Require @Param vm: PlayerViewModel;
  @Param ringSize: number = 0;
  @Param strokeWidth: number = 2;

  private ringRatio(): number {
    return progressRatio(this.vm.positionMs, this.vm.durationMs);
  }

  build() {
    RingProgress({
      value: this.ringRatio(),
      ringSize: this.ringSize,
      strokeWidth: this.strokeWidth
    })
  }
}
