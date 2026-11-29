import { CacheService } from '../../service/CacheService';
import { LIBRARY_TAB_ORDER_KEY } from '../../common/library/LibraryConstants';
import { DEFAULT_TAB_ORDER, VIEW_TABS } from '../../common/library/LibraryTypes';
import { normalizeTabOrder } from './LibraryTabs';

export function loadTabOrder(cache: CacheService): number[] {
  const raw: string = cache.getString(LIBRARY_TAB_ORDER_KEY, '');
  if (raw.length === 0) {
    return DEFAULT_TAB_ORDER.slice();
  }
  try {
    const values: number[] = JSON.parse(raw) as number[];
    return normalizeTabOrder(values, VIEW_TABS.length, DEFAULT_TAB_ORDER);
  } catch (err) {
    return DEFAULT_TAB_ORDER.slice();
  }
}

export function saveTabOrder(cache: CacheService, order: number[]): void {
  cache.putString(LIBRARY_TAB_ORDER_KEY, JSON.stringify(order));
}
