import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { noteFailure } from '../../common/SafeTask';
import { CoverFileRow } from '../../model/CoverFileRow';
import { CloudSyncPhase } from '../../model/CloudSyncState';
import { SongFileRow } from '../../model/SongFileRow';
import { SongMetaRow } from '../../model/SongMetaRow';
import { cloudFileSyncService } from '../../service/CloudFileSyncService';
import { cloudSyncService } from '../../service/CloudSyncService';
import { CloudUploadJournalCloud } from './CloudUploadJournal';

/** CloudUploadJournal 的默认云端适配器：委托 CloudSyncService 与文件同步服务。 */
export class CloudUploadJournalCloudService implements CloudUploadJournalCloud<common.UIAbilityContext> {
  deleteCoverFiles(context: common.UIAbilityContext, songKeys: string[]): Promise<void> {
    return cloudSyncService.tables.deleteCoverFiles(context, songKeys);
  }

  deleteSongMetaRows(context: common.UIAbilityContext, songKeys: string[]): Promise<void> {
    return cloudSyncService.tables.deleteSongMetaRows(context, songKeys);
  }

  deleteSongFiles(context: common.UIAbilityContext, songKeys: string[]): Promise<void> {
    return cloudSyncService.tables.deleteSongFiles(context, songKeys);
  }

  syncNow(context: common.UIAbilityContext): Promise<void> {
    return cloudSyncService.syncNow(context);
  }

  querySongFiles(): Promise<SongFileRow[]> {
    return cloudSyncService.tables.querySongFiles();
  }

  querySongMeta(): Promise<SongMetaRow[]> {
    return cloudSyncService.tables.querySongMeta();
  }

  queryCoverFiles(): Promise<CoverFileRow[]> {
    return cloudSyncService.tables.queryCoverFiles();
  }

  hasTables(): boolean {
    return cloudSyncService.hasTables();
  }

  phase(): CloudSyncPhase {
    return cloudSyncService.phase;
  }

  didLastSyncInclude(table: string): boolean {
    return cloudSyncService.didLastSyncInclude(table);
  }

  startFileSync(): void {
    cloudFileSyncService.start().catch((err: BusinessError) => {
      noteFailure('CloudAudio', 'startCloudFileSync', err);
    });
  }
}
