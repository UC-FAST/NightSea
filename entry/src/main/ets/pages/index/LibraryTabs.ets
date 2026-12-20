import { LibraryView } from '../../common/library/LibraryTypes';

/** 分类标签顺序：模式↔下标转换与旧数据归一化。 */
export function tabIndexForMode(order: number[], mode: number): number {
  const index: number = order.indexOf(mode);
  return index >= 0 ? index : 0;
}

/** 当前标签左右紧邻的合法下标（不含当前下标）；用于预加载相邻标签页。 */
export function adjacentTabIndices(index: number, count: number): number[] {
  const result: number[] = [];
  if (count <= 0 || index < 0 || index >= count) {
    return result;
  }
  if (index > 0) {
    result.push(index - 1);
  }
  if (index + 1 < count) {
    result.push(index + 1);
  }
  return result;
}

/** 跟手滑动方向推算目标标签下标：当前页左移（负偏移）切下一页，右移切上一页；无有效目标返回 -1。 */
export function adjacentIndexForSwipeOffset(index: number, currentOffset: number, count: number): number {
  if (count <= 0 || index < 0 || index >= count || !Number.isFinite(currentOffset) || currentOffset === 0) {
    return -1;
  }
  const target: number = currentOffset < 0 ? index + 1 : index - 1;
  return target >= 0 && target < count ? target : -1;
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
