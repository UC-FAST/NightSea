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

/** 按 NAS 是否可用过滤标签；完整顺序仍由调用方保留用于恢复位置。 */
export function visibleTabOrder(order: number[], showNas: boolean): number[] {
  if (showNas) {
    return order;
  }
  const visible: number[] = [];
  for (let i = 0; i < order.length; i++) {
    if (order[i] !== LibraryView.NAS) {
      visible.push(order[i]);
    }
  }
  return visible;
}

/** 仅当 NAS 标签从无到有或从有到无时返回 true；普通重排/换序返回 false。 */
export function nasTabVisibilityChanged(previous: number[], next: number[]): boolean {
  return (previous.indexOf(LibraryView.NAS) >= 0) !== (next.indexOf(LibraryView.NAS) >= 0);
}

/** 把拖拽结果归一化到当前可见标签集合，忽略隐藏、重复和越界模式。 */
export function normalizeVisibleTabOrder(values: number[], visible: number[]): number[] {
  const order: number[] = [];
  if (Array.isArray(values)) {
    for (let i = 0; i < values.length; i++) {
      const mode: number = values[i];
      if (visible.indexOf(mode) >= 0 && order.indexOf(mode) < 0) {
        order.push(mode);
      }
    }
  }
  for (let i = 0; i < visible.length; i++) {
    if (order.indexOf(visible[i]) < 0) {
      order.push(visible[i]);
    }
  }
  return order;
}

/**
 * NAS 隐藏期间重排可见标签后，把隐藏模式合并回完整顺序。
 * 插入点取原顺序中位于隐藏模式之前的可见邻居在新顺序中的最大下标 + 1。
 */
export function mergeHiddenTabOrder(full: number[], visible: number[], hiddenMode: number): number[] {
  const hiddenIndex: number = full.indexOf(hiddenMode);
  const merged: number[] = visible.slice();
  if (hiddenIndex < 0) {
    return merged;
  }
  let insertAt: number = 0;
  for (let i = 0; i < hiddenIndex; i++) {
    const visibleIndex: number = merged.indexOf(full[i]);
    if (visibleIndex >= 0) {
      insertAt = Math.max(insertAt, visibleIndex + 1);
    }
  }
  merged.splice(Math.min(insertAt, merged.length), 0, hiddenMode);
  return merged;
}
