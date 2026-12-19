import {
  CLOUD_SYNC_CODE_BLOCKED_BY_NETWORK_STRATEGY,
  CLOUD_SYNC_CODE_LOCKED_BY_OTHERS,
  CLOUD_SYNC_CODE_NETWORK_ERROR,
  CLOUD_SYNC_CODE_NO_SPACE_FOR_ASSET,
  CLOUD_SYNC_CODE_PLAYLIST_RETRY,
  CLOUD_SYNC_CODE_RECORD_LIMIT_EXCEEDED,
  CLOUD_SYNC_CODE_SUCCESS,
  CLOUD_SYNC_CODE_TIMEOUT,
  CloudSyncPhase,
  CloudSyncSnapshot
} from '../model/CloudSyncState';

export function failedSyncTables(snapshot: CloudSyncSnapshot): string {
  const names: string[] = [];
  for (const result of snapshot.tableResults) {
    if (result.failed > 0) {
      names.push(result.table);
    }
  }
  return names.join(',');
}

/** 同步表名到本地化名称资源 key 的映射；未知表返回空串。 */
export function cloudSyncTableLabelKey(table: string): string {
  if (table === 'playlists') {
    return 'cloud_sync_table_playlists';
  }
  if (table === 'songmeta') {
    return 'cloud_sync_table_songmeta';
  }
  if (table === 'songfiles') {
    return 'cloud_sync_table_songfiles';
  }
  if (table === 'songcovers') {
    return 'cloud_sync_table_songcovers';
  }
  if (table === 'songlyrics') {
    return 'cloud_sync_table_songlyrics';
  }
  if (table === 'blockedstates') {
    return 'cloud_sync_table_blockedstates';
  }
  if (table === 'playlists_migrate') {
    return 'cloud_sync_table_playlists_migrate';
  }
  if (table === 'playlistmembers') {
    return 'cloud_sync_table_playlistmembers';
  }
  if (table === 'nasconnections') {
    return 'cloud_sync_table_nasconnections';
  }
  return '';
}

/** 失败表的本地化名称资源 key 列表（按 tableResults 顺序去重）。 */
export function failedSyncTableKeys(snapshot: CloudSyncSnapshot): string[] {
  const keys: string[] = [];
  for (const result of snapshot.tableResults) {
    if (result.failed <= 0) {
      continue;
    }
    const key: string = cloudSyncTableLabelKey(result.table);
    if (key.length > 0 && keys.indexOf(key) < 0) {
      keys.push(key);
    }
  }
  return keys;
}

/** 是否存在失败表之外的其它表结果（用于区分部分失败与整体失败文案）。 */
export function syncFailureHasOtherTables(snapshot: CloudSyncSnapshot): boolean {
  let hasFailed: boolean = false;
  let hasOther: boolean = false;
  for (const result of snapshot.tableResults) {
    if (result.failed > 0) {
      hasFailed = true;
    } else {
      hasOther = true;
    }
  }
  return hasFailed && hasOther;
}

/** 失败表文案模板 key：仅该表失败用“XX同步失败”，有其它表用“其余数据已同步，XX同步失败”。 */
export function syncFailureTableMessageKey(snapshot: CloudSyncSnapshot): string {
  if (failedSyncTableKeys(snapshot).length === 0) {
    return '';
  }
  return syncFailureHasOtherTables(snapshot)
    ? 'cloud_sync_partial_failed_tables' : 'cloud_sync_failed_tables';
}

/** 无具体失败表信息时的兜底文案 key：非 0 返回码不再向用户暴露错误码数字。 */
export function syncFailureFallbackKey(code: number): string {
  return code !== CLOUD_SYNC_CODE_SUCCESS ? 'cloud_sync_failed_generic' : 'cloud_sync_incomplete';
}

export function canOfferForceSync(snapshot: CloudSyncSnapshot): boolean {
  if (snapshot.phase !== CloudSyncPhase.FAILED) {
    return false;
  }
  if (snapshot.code === 2 || snapshot.code === 3) {
    return false;
  }
  return snapshot.code === 1 || snapshot.failed > 0;
}

/** 返回码对应的提示文案 key；无专用文案返回空串。 */
export function syncFailureMessageKey(code: number, failedTables: string): string {
  if (code === CLOUD_SYNC_CODE_PLAYLIST_RETRY && failedTables.indexOf('playlists') >= 0) {
    return 'cloud_sync_playlist_conflict';
  }
  if (code === CLOUD_SYNC_CODE_NETWORK_ERROR) {
    return 'cloud_sync_network_error';
  }
  if (code === CLOUD_SYNC_CODE_LOCKED_BY_OTHERS) {
    return 'cloud_sync_locked_by_others';
  }
  if (code === CLOUD_SYNC_CODE_RECORD_LIMIT_EXCEEDED) {
    return 'cloud_sync_record_limit';
  }
  if (code === CLOUD_SYNC_CODE_NO_SPACE_FOR_ASSET) {
    return 'cloud_sync_no_space';
  }
  if (code === CLOUD_SYNC_CODE_BLOCKED_BY_NETWORK_STRATEGY) {
    return 'cloud_sync_network_policy';
  }
  if (code === CLOUD_SYNC_CODE_TIMEOUT) {
    return 'cloud_sync_timeout';
  }
  return '';
}

/** 服务层拼接的内部失败串（batch: 4 / playlists: 4 / xxx: finish timeout / failed items: 3）。 */
export function isSyntheticSyncMessage(message: string): boolean {
  const text: string = message.trim();
  if (text.endsWith(': finish timeout')) {
    return true;
  }
  const sep: number = text.indexOf(': ');
  if (sep <= 0) {
    return false;
  }
  const tail: string = text.substring(sep + 2).trim();
  return tail.length > 0 && Number.isFinite(Number(tail));
}
