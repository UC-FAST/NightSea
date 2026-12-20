import { common } from '@kit.AbilityKit';
import { Song } from '../../model/Song';
import { SongFileRow } from '../../model/SongFileRow';
import { CloudAudioUploadFile, CloudAudioRestoreResult } from './CloudAudioStore';

/** 云音频本地副本与云端文件读写；由 LibraryStorageService 暴露的领域访问对象实现。 */
export interface CloudAudioFileAccess {
  removeUploadedAudioCopy(song: Song): void;
  removeRestoredAudioCopy(context: common.UIAbilityContext, songId: string,
    fileName: string): boolean;
  removeLegacyCloudAudioCache(context: common.UIAbilityContext, song: Song): boolean;
  removeCloudFile(context: common.UIAbilityContext, cloudPath: string): void;
  prepareCloudAudioFile(context: common.UIAbilityContext,
    song: Song): Promise<CloudAudioUploadFile | undefined>;
  restoreCloudAudio(context: common.UIAbilityContext, songId: string,
    row: SongFileRow): Promise<CloudAudioRestoreResult>;
}
