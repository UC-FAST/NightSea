import {
  CLOUD_SYNC_CODE_BLOCKED_BY_NETWORK_STRATEGY,
  CLOUD_SYNC_CODE_LOCKED_BY_OTHERS,
  CLOUD_SYNC_CODE_NETWORK_ERROR,
  CLOUD_SYNC_CODE_NO_SPACE_FOR_ASSET,
  CLOUD_SYNC_CODE_PLAYLIST_RETRY,
  CLOUD_SYNC_CODE_RECORD_LIMIT_EXCEEDED,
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
