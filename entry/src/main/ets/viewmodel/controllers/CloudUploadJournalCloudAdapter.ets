import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { noteFailure } from '../../common/BackgroundFailure';
import { CoverFileRow } from '../../model/CoverFileRow';
import { CloudSyncPhase } from '../../model/CloudSyncState';
import { SongFileRow } from '../../model/SongFileRow';
import { SongMetaRow } from '../../model/SongMetaRow';
import { cloudFileSyncService } from '../../service/CloudFileSyncService';
import { cloudTableSyncService } from '../../service/CloudTableSyncService';
import { CloudUploadJournalCloud } from './CloudUploadJournal';

/** CloudUploadJournal 的默认云端适配器：委托 CloudTableSyncService 与文件同步服务。 */
export class CloudUploadJournalCloudAdapter implements CloudUploadJournalCloud<common.UIAbilityContext> {
  deleteCoverFiles(context: common.UIAbilityContext, songKeys: string[]): Promise<void> {
    return cloudTableSyncService.tables.deleteCoverFiles(context, songKeys);
  }

  deleteSongMetaRows(context: common.UIAbilityContext, songKeys: string[]): Promise<void> {
    return cloudTableSyncService.tables.deleteSongMetaRows(context, songKeys);
  }

  deleteSongFiles(context: common.UIAbilityContext, songKeys: string[]): Promise<void> {
    return cloudTableSyncService.tables.deleteSongFiles(context, songKeys);
  }

  syncNow(context: common.UIAbilityContext): Promise<void> {
    return cloudTableSyncService.syncNow(context);
  }

  querySongFiles(): Promise<SongFileRow[]> {
    return cloudTableSyncService.tables.querySongFiles();
  }

  querySongMeta(): Promise<SongMetaRow[]> {
    return cloudTableSyncService.tables.querySongMeta();
  }

  queryCoverFiles(): Promise<CoverFileRow[]> {
    return cloudTableSyncService.tables.queryCoverFiles();
  }

  hasTables(): boolean {
    return cloudTableSyncService.hasTables();
  }

  phase(): CloudSyncPhase {
    return cloudTableSyncService.phase;
  }

  didLastSyncInclude(table: string): boolean {
    return cloudTableSyncService.didLastSyncInclude(table);
  }

  startFileSync(): void {
    cloudFileSyncService.start().catch((err: BusinessError) => {
      noteFailure('CloudAudio', 'startCloudFileSync', err);
    });
  }
}
