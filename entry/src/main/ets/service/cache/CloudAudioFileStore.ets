import { common } from '@kit.AbilityKit';
import { Song } from '../../model/Song';
import { SongFileRow } from '../../model/SongFileRow';
import { CloudAudioFile, CloudAudioRestoreResult } from './CloudAudioStore';

/** 云音频本地副本与云端文件读写；由 CacheService 暴露的领域访问对象实现。 */
export interface CloudAudioFileStore {
  removeCloudAudioCopy(song: Song): void;
  removeCloudLibraryAudioCopy(context: common.UIAbilityContext, songId: string,
    fileName: string): boolean;
  removeLegacyCloudAudioCopy(context: common.UIAbilityContext, song: Song): boolean;
  removeCloudFile(context: common.UIAbilityContext, cloudPath: string): void;
  prepareCloudAudioFile(context: common.UIAbilityContext,
    song: Song): Promise<CloudAudioFile | undefined>;
  restoreCloudAudio(context: common.UIAbilityContext, songId: string,
    row: SongFileRow): Promise<CloudAudioRestoreResult>;
}
