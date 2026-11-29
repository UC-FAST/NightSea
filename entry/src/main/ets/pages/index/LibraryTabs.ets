import { LibraryView } from '../../common/library/LibraryTypes';

/** 分类标签顺序：模式↔下标转换与旧数据归一化。 */
export function tabIndexForMode(order: number[], mode: number): number {
  const index: number = order.indexOf(mode);
  return index >= 0 ? index : 0;
}

export function modeAtTabIndex(order: number[], index: number): number {
  return index >= 0 && index < order.length ? order[index] : LibraryView.SONGS;
}

export function normalizeTabOrder(values: number[], validCount: number, defaultOrder: number[]): number[] {
  const order: number[] = [];
  if (Array.isArray(values)) {
    for (let i = 0; i < values.length; i++) {
      const mode: number = values[i];
      if (Number.isInteger(mode) && mode >= 0 && mode < validCount && order.indexOf(mode) < 0) {
        order.push(mode);
      }
    }
  }
  for (let i = 0; i < defaultOrder.length; i++) {
    if (order.indexOf(defaultOrder[i]) < 0) {
      order.push(defaultOrder[i]);
    }
  }
  return order;
}
