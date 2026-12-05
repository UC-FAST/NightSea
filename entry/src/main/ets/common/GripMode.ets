/** 智感握姿档位：自动跟随握姿，或固定索引在左/右侧。 */
export enum GripMode {
  AUTO = 0,
  LEFT = 1,
  RIGHT = 2
}

/** 支持自动时：0=自动、1=左手、2=右手；不支持自动时：0=左手、1=右手。 */
export function gripIndexFromMode(mode: GripMode, autoAvailable: boolean): number {
  if (autoAvailable) {
    if (mode === GripMode.LEFT) {
      return 1;
    }
    if (mode === GripMode.RIGHT) {
      return 2;
    }
    return 0;
  }
  return mode === GripMode.LEFT ? 0 : 1;
}

/** UI 下标映射回模式；不支持自动时，越界或自动值统一落到右手。 */
export function gripModeFromIndex(index: number, autoAvailable: boolean): GripMode {
  if (autoAvailable) {
    if (index === 1) {
      return GripMode.LEFT;
    }
    if (index === 2) {
      return GripMode.RIGHT;
    }
    return GripMode.AUTO;
  }
  return index === 0 ? GripMode.LEFT : GripMode.RIGHT;
}
