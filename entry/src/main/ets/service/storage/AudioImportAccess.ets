import { Song } from '../../model/Song';

/** 音频/歌词导入与文件夹刷新；由 LibraryStorageService 暴露的领域访问对象实现。 */
export interface AudioImportAccess {
  importAudio(uri: string, id: string, copyToSandbox?: boolean): Promise<Song | undefined>;
  importAudioFromFolder(uri: string, id: string, folderName: string,
    sourceFolder: string, sourceSize?: number, sourceModifiedAt?: number,
    copyToSandbox?: boolean, logicalSourcePath?: string,
    preferredTitle?: string): Promise<Song | undefined>;
  refreshAudioFromFolder(uri: string, existing: Song, folderName: string,
    sourceFolder: string, sourceSize: number, sourceModifiedAt: number,
    copyToSandbox?: boolean): Promise<Song | undefined>;
  refreshMovedMetadata(uri: string, song: Song, previousSourcePath: string): Promise<boolean>;
  importLyricsFromUri(uri: string, id: string, preserveOffsetMs?: number): boolean;
}
