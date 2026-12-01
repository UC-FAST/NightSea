export enum GripSide {
  NONE = 0,
  LEFT = 1,
  RIGHT = 2
}

/** 1/2 对应 motion.HoldingHandStatus 的 LEFT/RIGHT_HAND_HELD。 */
export function gripSideFromStatus(status: number): GripSide {
  if (status === 1) {
    return GripSide.LEFT;
  }
  if (status === 2) {
    return GripSide.RIGHT;
  }
  return GripSide.NONE;
}
