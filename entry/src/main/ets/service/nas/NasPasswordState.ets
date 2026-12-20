/** 连接密码状态：只描述是否存在密码，不包含密码内容。 */
export enum NasPasswordState {
  UNKNOWN = 0,
  EMPTY = 1,
  LOCAL = 2,
  NOT_SYNCED = 3
}

/** 某个连接的密码状态；用于 controller 的可观察状态数组。 */
export class NasPasswordStatus {
  connectionId: string = '';
  state: NasPasswordState = NasPasswordState.UNKNOWN;
}

/**
 * 本机 AssetStore 查询结果 + 云端 hasPassword 标记 → 展示状态。
 * localHasPassword 为 undefined 表示本机查询失败，不能误判为空密码。
 */
export function resolveNasPasswordState(
  localHasPassword: boolean | undefined,
  cloudHasPassword: boolean
): NasPasswordState {
  if (localHasPassword === undefined) {
    return NasPasswordState.UNKNOWN;
  }
  if (localHasPassword) {
    return NasPasswordState.LOCAL;
  }
  return cloudHasPassword ? NasPasswordState.NOT_SYNCED : NasPasswordState.EMPTY;
}
