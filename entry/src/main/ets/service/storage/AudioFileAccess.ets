import { common } from '@kit.AbilityKit';
import { Song } from '../../model/Song';
import { SongFileRow } from '../../model/SongFileRow';
import { AudioImportAccess } from './AudioImportAccess';
import { AudioImporter } from './AudioImporter';
import { CloudAudioFileAccess } from './CloudAudioFileAccess';
import { CloudAudioUploadFile, CloudAudioRestoreResult, CloudAudioStore } from './CloudAudioStore';

/** 云音频本地副本读写与音频/歌词导入访问实现。 */
export class AudioFileAccess implements CloudAudioFileAccess, AudioImportAccess {
  private cloudAudioStore: CloudAudioStore;
  private getAudioImporter: () => AudioImporter;

  constructor(cloudAudioStore: CloudAudioStore, getAudioImporter: () => AudioImporter) {
    this.cloudAudioStore = cloudAudioStore;
    this.getAudioImporter = getAudioImporter;
  }

  // ---------------- CloudAudioFileAccess ----------------

  removeUploadedAudioCopy(song: Song): void {
    this.cloudAudioStore.removeUploadedAudioCopy(song);
  }

  removeRestoredAudioCopy(context: common.UIAbilityContext, songId: string,
    fileName: string): boolean {
    return this.cloudAudioStore.removeRestoredAudioCopy(context, songId, fileName);
  }

  removeLegacyCloudAudioCache(context: common.UIAbilityContext, song: Song): boolean {
    return this.cloudAudioStore.removeLegacyCloudAudioCache(context, song);
  }

  removeCloudFile(context: common.UIAbilityContext, cloudPath: string): void {
    this.cloudAudioStore.removeCloudFile(context, cloudPath);
  }

  async prepareCloudAudioFile(context: common.UIAbilityContext,
    song: Song): Promise<CloudAudioUploadFile | undefined> {
    return this.cloudAudioStore.prepareCloudAudioFile(context, song);
  }

  async restoreCloudAudio(context: common.UIAbilityContext, songId: string,
    row: SongFileRow): Promise<CloudAudioRestoreResult> {
    return this.cloudAudioStore.restoreCloudAudio(context, songId, row);
  }

  // ---------------- AudioImportAccess ----------------

  async importAudio(uri: string, id: string, copyToSandbox: boolean = true): Promise<Song | undefined> {
    return this.getAudioImporter().importAudio(uri, id, copyToSandbox);
  }

  async importAudioFromFolder(uri: string, id: string, folderName: string,
    sourceFolder: string, sourceSize: number = 0, sourceModifiedAt: number = 0,
    copyToSandbox: boolean = true, logicalSourcePath: string = '',
    preferredTitle: string = ''): Promise<Song | undefined> {
    return this.getAudioImporter().importAudioFromFolder(uri, id, folderName,
      sourceFolder, sourceSize, sourceModifiedAt, copyToSandbox, logicalSourcePath, preferredTitle);
  }

  async refreshAudioFromFolder(uri: string, existing: Song, folderName: string,
    sourceFolder: string, sourceSize: number, sourceModifiedAt: number,
    copyToSandbox: boolean = true): Promise<Song | undefined> {
    return this.getAudioImporter().refreshAudioFromFolder(uri, existing, folderName,
      sourceFolder, sourceSize, sourceModifiedAt, copyToSandbox);
  }

  async refreshMovedMetadata(uri: string, song: Song, previousSourcePath: string): Promise<boolean> {
    return this.getAudioImporter().refreshMovedMetadata(uri, song, previousSourcePath);
  }

  importLyricsFromUri(uri: string, id: string, preserveOffsetMs: number = -1): boolean {
    return this.getAudioImporter().importLyricsFromUri(uri, id, preserveOffsetMs);
  }
}
