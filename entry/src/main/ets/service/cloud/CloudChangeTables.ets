import {
  TABLE_SONG_COVERS, TABLE_SONG_FILES, TABLE_SONG_META
} from './CloudTableDefinitions';

function isMediaTable(table: string): boolean {
  return table === TABLE_SONG_META || table === TABLE_SONG_FILES || table === TABLE_SONG_COVERS;
}

/**
 * 云端变更通知只携带变化表名。歌曲列表依赖 songmeta + songfiles（+ 封面）整体：
 * 只拉被通知的单表会出现“只拉到元数据、没有音频行”或反向缺失，
 * reloadCloudLibrary 因缺行跳过新歌，表现为 B 端必须手动下拉刷新。
 * 任一媒体表变化时把整组已注册的媒体表一起同步。
 */
export function expandCloudChangedTables(changedTables: string[],
  registeredTables: string[]): string[] {
  const selected: string[] = [];
  const addIfRegistered = (table: string): void => {
    if (registeredTables.indexOf(table) >= 0 && selected.indexOf(table) < 0) {
      selected.push(table);
    }
  };
  let mediaChanged: boolean = false;
  for (const table of changedTables) {
    if (isMediaTable(table)) {
      mediaChanged = true;
      break;
    }
  }
  if (mediaChanged) {
    addIfRegistered(TABLE_SONG_META);
    addIfRegistered(TABLE_SONG_FILES);
    addIfRegistered(TABLE_SONG_COVERS);
  }
  for (const table of changedTables) {
    addIfRegistered(table);
  }
  return selected;
}
