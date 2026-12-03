import { avSession } from '@kit.AVSessionKit';
import { media } from '@kit.MediaKit';
import { PlayModeType } from '../../model/PlayMode';

/** avSession LoopMode 与播放模式互转。 */
export function toPlayMode(mode: avSession.LoopMode): PlayModeType {
  if (mode === avSession.LoopMode.LOOP_MODE_SEQUENCE) {
    return PlayModeType.SEQUENCE;
  }
  if (mode === avSession.LoopMode.LOOP_MODE_SINGLE) {
    return PlayModeType.SINGLE;
  }
  if (mode === avSession.LoopMode.LOOP_MODE_SHUFFLE) {
    return PlayModeType.SHUFFLE;
  }
  return PlayModeType.LIST;
}

export function toAvLoopMode(mode: PlayModeType): avSession.LoopMode {
  if (mode === PlayModeType.SEQUENCE) {
    return avSession.LoopMode.LOOP_MODE_SEQUENCE;
  }
  if (mode === PlayModeType.SINGLE) {
    return avSession.LoopMode.LOOP_MODE_SINGLE;
  }
  if (mode === PlayModeType.SHUFFLE) {
    return avSession.LoopMode.LOOP_MODE_SHUFFLE;
  }
  return avSession.LoopMode.LOOP_MODE_LIST;
}

/** 应用倍速值（0.5–2.0）映射到 AVPlayer 的固定枚举。 */
export function toAvPlaybackSpeed(speed: number): media.PlaybackSpeed {
  if (speed === 0.5) {
    return media.PlaybackSpeed.SPEED_FORWARD_0_50_X;
  }
  if (speed === 0.75) {
    return media.PlaybackSpeed.SPEED_FORWARD_0_75_X;
  }
  if (speed === 1.25) {
    return media.PlaybackSpeed.SPEED_FORWARD_1_25_X;
  }
  if (speed === 1.5) {
    return media.PlaybackSpeed.SPEED_FORWARD_1_50_X;
  }
  if (speed === 1.75) {
    return media.PlaybackSpeed.SPEED_FORWARD_1_75_X;
  }
  if (speed === 2.0) {
    return media.PlaybackSpeed.SPEED_FORWARD_2_00_X;
  }
  return media.PlaybackSpeed.SPEED_FORWARD_1_00_X;
}
