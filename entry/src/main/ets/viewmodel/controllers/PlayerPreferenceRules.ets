import { SongSortMode } from '../../model/Song';

/**
 * 统计变化后是否需要登记统计重排：
 * 播放次数排序只在次数变化时重排；最近播放排序每次统计变化都重排；其它排序不受影响。
 */
export function statsSortApplies(sortMode: SongSortMode, countChanged: boolean): boolean {
  if (sortMode === SongSortMode.PLAY_COUNT) {
    return countChanged;
  }
  return sortMode === SongSortMode.RECENT;
}

/** 切换文件夹自动同步键；状态未变化返回 undefined，否则返回新数组（不修改入参）。 */
export function toggleFolderKey(keys: string[], key: string, enabled: boolean): string[] | undefined {
  const index: number = keys.indexOf(key);
  if (enabled === (index >= 0)) {
    return undefined;
  }
  const next: string[] = keys.slice();
  if (enabled) {
    next.push(key);
  } else {
    next.splice(index, 1);
  }
  return next;
}

/** 过滤空键并去重，保持首次出现顺序。 */
export function dedupeFolderKeys(parsed: string[]): string[] {
  const list: string[] = [];
  for (let i = 0; i < parsed.length; i++) {
    const key: string = parsed[i];
    if (key.length > 0 && list.indexOf(key) < 0) {
      list.push(key);
    }
  }
  return list;
}
