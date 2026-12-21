import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { SongMetaRow } from '../../model/SongMetaRow';
import { SONG_DELETED_MARKER } from './CloudSongTombstone';
import { CloudSyncRows } from './CloudSyncRows';
import { TABLE_SONG_META } from './CloudTableDefinitions';
import { mergeOwnedSongKeys } from './CloudOwnedKeysRules';
import { CloudLoudnessValues, mergeCloudLoudnessOnMetaWrite } from './LoudnessCloudRules';

export class SongMetaDiffResult {
  inserted: number = 0;
  updated: number = 0;

  changed(): boolean {
    return this.inserted > 0 || this.updated > 0;
  }
}

/** songmeta 表差量写入与上传前校验。 */
export class CloudSongMetaStore {
  private initFn: (context: common.UIAbilityContext) => Promise<boolean>;
  private getStore: () => relationalStore.RdbStore | undefined;
  private loadOwnedKeys: (context: common.UIAbilityContext) => Set<string>;
  private saveOwnedKeys: (context: common.UIAbilityContext, keys: Set<string>) => void;

  constructor(initFn: (context: common.UIAbilityContext) => Promise<boolean>,
    getStore: () => relationalStore.RdbStore | undefined,
    loadOwnedKeys: (context: common.UIAbilityContext) => Set<string>,
    saveOwnedKeys: (context: common.UIAbilityContext, keys: Set<string>) => void) {
    this.initFn = initFn;
    this.getStore = getStore;
    this.loadOwnedKeys = loadOwnedKeys;
    this.saveOwnedKeys = saveOwnedKeys;
  }

  async applySongMeta(context: common.UIAbilityContext,
    rows: SongMetaRow[], partial: boolean = false): Promise<SongMetaDiffResult> {
    const diff: SongMetaDiffResult = new SongMetaDiffResult();
    const ok: boolean = await this.initFn(context);
    const store: relationalStore.RdbStore | undefined = this.getStore();
    if (!ok || store === undefined) {
      return diff;
    }
    const existing: Map<string, string> = new Map<string, string>();
    const existingCounts: Map<string, number> = new Map<string, number>();
    const existingLoudness: Map<string, CloudLoudnessValues> = new Map<string, CloudLoudnessValues>();
    const tombstoneKeys: Set<string> = new Set<string>();
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync(
        'SELECT songKey,title,artist,album,durationSec,sizeBytes,playCount,contentHash,folder,' +
          'updatedAt,loudnessLufs,loudnessPeak FROM songmeta');
      const keyIndex: number = resultSet.getColumnIndex('songKey');
      const titleIndex: number = resultSet.getColumnIndex('title');
      const artistIndex: number = resultSet.getColumnIndex('artist');
      const albumIndex: number = resultSet.getColumnIndex('album');
      const durationIndex: number = resultSet.getColumnIndex('durationSec');
      const sizeIndex: number = resultSet.getColumnIndex('sizeBytes');
      const countIndex: number = resultSet.getColumnIndex('playCount');
      const hashIndex: number = resultSet.getColumnIndex('contentHash');
      const folderIndex: number = resultSet.getColumnIndex('folder');
      const updatedIndex: number = resultSet.getColumnIndex('updatedAt');
      const lufsIndex: number = resultSet.getColumnIndex('loudnessLufs');
      const peakIndex: number = resultSet.getColumnIndex('loudnessPeak');
      while (resultSet.goToNextRow()) {
        const key: string = resultSet.getString(keyIndex);
        if (key.length === 0) {
          continue;
        }
        existingCounts.set(key, resultSet.getLong(countIndex));
        const contentHash: string = resultSet.getString(hashIndex);
        if (contentHash === SONG_DELETED_MARKER) {
          tombstoneKeys.add(key);
        }
        const loudness: CloudLoudnessValues = new CloudLoudnessValues();
        if (!resultSet.isColumnNull(lufsIndex) && !resultSet.isColumnNull(peakIndex)) {
          loudness.ready = true;
          loudness.lufs = resultSet.getDouble(lufsIndex);
          loudness.peak = resultSet.getDouble(peakIndex);
        }
        existingLoudness.set(key, loudness);
        existing.set(key, CloudSyncRows.songMetaSignature(
          resultSet.getString(titleIndex),
          resultSet.getString(artistIndex),
          resultSet.getString(albumIndex),
          resultSet.getLong(durationIndex),
          resultSet.getLong(sizeIndex),
          resultSet.getLong(countIndex),
          contentHash,
          resultSet.getString(folderIndex),
          resultSet.getLong(updatedIndex),
          loudness.ready, loudness.lufs, loudness.peak));
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `read songmeta failed: ${err.code} ${err.message}`);
      return diff;
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) {
          Logger.warn('CloudSync', 'close songmeta result set failed');
        }
      }
    }
    const desired: Map<string, SongMetaRow> = new Map<string, SongMetaRow>();
    for (const row of rows) {
      if (row.songKey.length > 0) {
        desired.set(row.songKey, row);
      }
    }
    desired.forEach((row: SongMetaRow, key: string) => {
      const cloudCount: number | undefined = existingCounts.get(key);
      if (cloudCount !== undefined && cloudCount > row.playCount) {
        row.playCount = cloudCount;
      }
      const oldLoudness: CloudLoudnessValues | undefined = existingLoudness.get(key);
      const merged: CloudLoudnessValues = mergeCloudLoudnessOnMetaWrite(
        row.loudnessReady, row.loudnessLufs, row.loudnessPeak,
        oldLoudness !== undefined && oldLoudness.ready,
        oldLoudness !== undefined ? oldLoudness.lufs : 0,
        oldLoudness !== undefined ? oldLoudness.peak : 0);
      row.loudnessReady = merged.ready;
      row.loudnessLufs = merged.lufs;
      row.loudnessPeak = merged.peak;
    });
    const toInsert: SongMetaRow[] = [];
    const toUpdate: SongMetaRow[] = [];
    desired.forEach((row: SongMetaRow, key: string) => {
      // 墓碑优先：自动元数据推送不能复活已删除歌曲，手动上传走 forceUploadSongMeta。
      if (tombstoneKeys.has(key)) {
        return;
      }
      const old: string | undefined = existing.get(key);
      if (old === undefined) {
        toInsert.push(row);
      } else if (old !== CloudSyncRows.songMetaSignatureOf(row)) {
        toUpdate.push(row);
      }
    });
    if (toInsert.length === 0 && toUpdate.length === 0) {
      Logger.info('CloudSync', 'songmeta diff: no changes');
      return diff;
    }
    try {
      store.beginTransaction();
      if (toInsert.length > 0) {
        const valuesList: relationalStore.ValuesBucket[] = [];
        for (const row of toInsert) {
          valuesList.push(CloudSyncRows.songMetaValues(row));
        }
        store.batchInsertSync(TABLE_SONG_META, valuesList);
      }
      for (const row of toUpdate) {
        store.insertSync(TABLE_SONG_META, CloudSyncRows.songMetaValues(row),
          relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      }
      store.commit();
      diff.inserted = toInsert.length;
      diff.updated = toUpdate.length;
    } catch (error) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        Logger.warn('CloudSync', 'songmeta rollback failed');
      }
      const err = error as BusinessError;
      Logger.warn('CloudSync', `apply songmeta failed: ${err.code} ${err.message}`);
      return new SongMetaDiffResult();
    }
    const desiredKeys: Set<string> = new Set<string>();
    desired.forEach((row: SongMetaRow, key: string) => {
      desiredKeys.add(key);
    });
    const ownedKeys: Set<string> = partial
      ? mergeOwnedSongKeys(this.loadOwnedKeys(context), desiredKeys) : desiredKeys;
    this.saveOwnedKeys(context, ownedKeys);
    Logger.info('CloudSync', `songmeta diff inserted=${diff.inserted} updated=${diff.updated}`);
    return diff;
  }
}
