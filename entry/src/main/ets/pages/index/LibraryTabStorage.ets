import { SettingsAccess } from '../../common/SettingsAccess';
import { LIBRARY_TAB_ORDER_KEY } from '../../common/library/LibraryConstants';
import { DEFAULT_TAB_ORDER, VIEW_TABS } from '../../common/library/LibraryTypes';
import { normalizeTabOrder } from './LibraryTabOrder';

export function loadTabOrder(settings: SettingsAccess): number[] {
  const raw: string = settings.getString(LIBRARY_TAB_ORDER_KEY, '');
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

export function saveTabOrder(settings: SettingsAccess, order: number[]): void {
  settings.putString(LIBRARY_TAB_ORDER_KEY, JSON.stringify(order));
}
