import { BlockedState } from '../../model/BlockedState';

/**
 * 逐表写入 API 的纯判定逻辑（不触碰 RDB / 偏好 / 调度），供 CloudTableApi 与单测共用。
 */

/** 屏蔽名单写入时跳过空 songKey 的行，保持原有顺序。 */
export function selectWritableBlockedStates(states: BlockedState[]): BlockedState[] {
  return states.filter((state: BlockedState) => state.songKey.length > 0);
}
