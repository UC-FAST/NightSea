import { avSession } from '@kit.AVSessionKit';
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
