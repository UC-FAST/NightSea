import { CloudSyncPhase, CloudSyncSnapshot } from '../model/CloudSyncState';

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
