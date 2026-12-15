import { common } from '@kit.AbilityKit';
import { Song } from '../../model/Song';
import { SongFileRow } from '../../model/SongFileRow';
import { AudioImportAccess } from './AudioImportAccess';
import { AudioImportStore } from './AudioImportStore';
import { CloudAudioFileStore } from './CloudAudioFileStore';
import { CloudAudioFile, CloudAudioRestoreResult, CloudAudioStore } from './CloudAudioStore';

/** 云音频本地副本读写与音频/歌词导入访问实现。 */
export class AudioFileCacheAccess implements CloudAudioFileStore, AudioImportAccess {
  private cloudAudioStore: CloudAudioStore;
  private getAudioImportStore: () => AudioImportStore;

  constructor(cloudAudioStore: CloudAudioStore, getAudioImportStore: () => AudioImportStore) {
    this.cloudAudioStore = cloudAudioStore;
    this.getAudioImportStore = getAudioImportStore;
  }

  // ---------------- CloudAudioFileStore ----------------

  removeCloudAudioCopy(song: Song): void {
    this.cloudAudioStore.removeCloudAudioCopy(song);
  }

  removeCloudLibraryAudioCopy(context: common.UIAbilityContext, songId: string,
    fileName: string): boolean {
    return this.cloudAudioStore.removeCloudLibraryAudioCopy(context, songId, fileName);
  }

  removeLegacyCloudAudioCopy(context: common.UIAbilityContext, song: Song): boolean {
    return this.cloudAudioStore.removeLegacyCloudAudioCopy(context, song);
  }

  removeCloudFile(context: common.UIAbilityContext, cloudPath: string): void {
    this.cloudAudioStore.removeCloudFile(context, cloudPath);
  }

  async prepareCloudAudioFile(context: common.UIAbilityContext,
    song: Song): Promise<CloudAudioFile | undefined> {
    return this.cloudAudioStore.prepareCloudAudioFile(context, song);
  }

  async restoreCloudAudio(context: common.UIAbilityContext, songId: string,
    row: SongFileRow): Promise<CloudAudioRestoreResult> {
    return this.cloudAudioStore.restoreCloudAudio(context, songId, row);
  }

  // ---------------- AudioImportAccess ----------------

  async importAudio(uri: string, id: string, copyToSandbox: boolean = true): Promise<Song | undefined> {
    return this.getAudioImportStore().importAudio(uri, id, copyToSandbox);
  }

  async importAudioFromFolder(uri: string, id: string, folderName: string,
    sourceFolder: string, sourceSize: number = 0, sourceModifiedAt: number = 0,
    copyToSandbox: boolean = true, logicalSourcePath: string = '',
    preferredTitle: string = ''): Promise<Song | undefined> {
    return this.getAudioImportStore().importAudioFromFolder(uri, id, folderName,
      sourceFolder, sourceSize, sourceModifiedAt, copyToSandbox, logicalSourcePath, preferredTitle);
  }

  async refreshAudioFromFolder(uri: string, existing: Song, folderName: string,
    sourceFolder: string, sourceSize: number, sourceModifiedAt: number,
    copyToSandbox: boolean = true): Promise<Song | undefined> {
    return this.getAudioImportStore().refreshAudioFromFolder(uri, existing, folderName,
      sourceFolder, sourceSize, sourceModifiedAt, copyToSandbox);
  }

  async refreshMovedMetadata(uri: string, song: Song, previousSourcePath: string): Promise<boolean> {
    return this.getAudioImportStore().refreshMovedMetadata(uri, song, previousSourcePath);
  }

  importLyricsFromUri(uri: string, id: string, preserveOffsetMs: number = -1): boolean {
    return this.getAudioImportStore().importLyricsFromUri(uri, id, preserveOffsetMs);
  }
}
