import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { MS_PER_SECOND } from '../../common/Constants';
import { SongKey } from '../../common/SongKey';
import { CLOUD_AUDIO_DIR_NAME } from '../../common/CloudConstants';
import { ensureDir, fileExists, removeFile } from '../../common/FileUtil';
import { Song } from '../../model/Song';
import { SongFileRow } from '../../model/SongFileRow';

const FILE_NO_SPACE_CODE: number = 13900025;

/** 待上传的本地音频副本。 */
export class CloudAudioFile {
  localPath: string = '';
  fileName: string = '';
  sizeBytes: number = 0;
  updatedAt: number = 0;
}

/** 云音频还原结果：path 为空表示尚未就绪；storageFull 表示本地空间不足。 */
export class CloudAudioRestoreResult {
  path: string = '';
  storageFull: boolean = false;
}

/** 云音频上传副本与本地还原副本的文件读写。 */
export class CloudAudioStore {
  private cloudAudioDir: string = '';
  private cloudLibraryDir: string = '';

  initDirs(cloudAudioDir: string, cloudLibraryDir: string): void {
    this.cloudAudioDir = cloudAudioDir;
    this.cloudLibraryDir = cloudLibraryDir;
    ensureDir(this.cloudAudioDir);
    ensureDir(this.cloudLibraryDir);
  }

  /** 删除歌曲后清理其云音频上传副本；云端行由 CloudSyncService 独立处理。 */
  removeCloudAudioCopy(song: Song): void {
    const key: string = SongKey.of(song);
    if (key.length === 0) {
      return;
    }
    removeFile(`${this.cloudAudioDir}/${CloudAudioStore.hash(key)}.${this.extensionOf(song.filePath)}`);
  }

  /** 删除 files/cloud_library 下按歌曲 id 保存的下载副本。 */
  removeCloudLibraryAudioCopy(context: common.UIAbilityContext, songId: string,
    fileName: string): boolean {
    const extension: string = this.extensionOf(fileName);
    if (songId.length === 0 || extension.length === 0) {
      return false;
    }
    const target: string = `${context.filesDir}/cloud_library/${songId}.${extension}`;
    if (!fileExists(target)) {
      return false;
    }
    removeFile(target);
    return !fileExists(target);
  }

  /** 清理旧 cacheDir/cloud_audio 临时副本；系统云目录文件由 removeCloudFile 负责。 */
  removeLegacyCloudAudioCopy(context: common.UIAbilityContext, song: Song): boolean {
    const key: string = SongKey.of(song);
    if (key.length === 0 || context.cloudFileDir.length > 0) {
      return false;
    }
    const extension: string = this.extensionOf(song.filePath.length > 0
      ? song.filePath : song.cloudPath);
    if (extension.length === 0) {
      return false;
    }
    const target: string = `${context.cacheDir}/cloud_audio/${CloudAudioStore.hash(key)}.${extension}`;
    if (!fileExists(target)) {
      return false;
    }
    removeFile(target);
    return !fileExists(target);
  }

  /** 删除 cloudFileDir 下指定相对路径的云文件。 */
  removeCloudFile(context: common.UIAbilityContext, cloudPath: string): void {
    if (cloudPath.length === 0 || context.cloudFileDir.length === 0) {
      return;
    }
    removeFile(`${context.cloudFileDir}/${cloudPath}`);
  }

  /** 把歌曲音频复制到应用云文件目录，由系统云空间自动同步；失败返回 undefined。 */
  async prepareCloudAudioFile(context: common.UIAbilityContext,
    song: Song): Promise<CloudAudioFile | undefined> {
    const source: string = song.filePath;
    if (source.length === 0 || !fileExists(source)) {
      return undefined;
    }
    Logger.info('CloudAudio', `cloudFileDir=${context.cloudFileDir}`);
    const cloudDir: string = context.cloudFileDir.length > 0
      ? `${context.cloudFileDir}/${CLOUD_AUDIO_DIR_NAME}` : `${context.filesDir}/cloud_audio`;
    this.cloudAudioDir = cloudDir;
    ensureDir(this.cloudAudioDir);
    try {
      const sourceStat: fileIo.Stat = fileIo.statSync(source);
      const sourceMtime: number = Math.floor(sourceStat.mtime * MS_PER_SECOND);
      const extension: string = this.extensionOf(source);
      const songKey: string = SongKey.of(song);
      if (songKey.length === 0) {
        return undefined;
      }
      const fileName: string = `${CloudAudioStore.hash(songKey)}.${extension}`;
      const target: string = `${this.cloudAudioDir}/${fileName}`;
      let copyNeeded: boolean = true;
      if (fileExists(target)) {
        const targetStat: fileIo.Stat = fileIo.statSync(target);
        copyNeeded = targetStat.size !== sourceStat.size ||
          Math.floor(targetStat.mtime * MS_PER_SECOND) !== sourceMtime;
      }
      if (copyNeeded) {
        removeFile(target);
        await fileIo.copyFile(source, target);
      }
      const result: CloudAudioFile = new CloudAudioFile();
      result.localPath = target;
      result.fileName = fileName;
      result.sizeBytes = sourceStat.size;
      result.updatedAt = Math.max(song.modifiedAt, song.addedAt);
      return result;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudAudio', `prepare audio failed: ${err.code} ${err.message}`);
      return undefined;
    }
  }

  /** 从应用云文件目录读取音频并复制到本地曲库；文件尚未下发时返回空结果。 */
  async restoreCloudAudio(context: common.UIAbilityContext, songId: string,
    row: SongFileRow): Promise<CloudAudioRestoreResult> {
    const result: CloudAudioRestoreResult = new CloudAudioRestoreResult();
    if (row.cloudPath.length === 0 || songId.length === 0 || context.cloudFileDir.length === 0) {
      return result;
    }
    if (this.cloudLibraryDir.length === 0) {
      this.cloudLibraryDir = `${context.filesDir}/cloud_library`;
      ensureDir(this.cloudLibraryDir);
    }
    const extension: string = this.extensionOf(row.fileName);
    const target: string = `${this.cloudLibraryDir}/${songId}.${extension}`;
    if (fileExists(target)) {
      try {
        const existing: fileIo.Stat = fileIo.statSync(target);
        if (row.sizeBytes <= 0 || existing.size === row.sizeBytes) {
          result.path = target;
          return result;
        }
      } catch (error) {
        const err = error as BusinessError;
        Logger.warn('CloudAudio', `stat cloud audio failed: ${err.code} ${err.message}`);
      }
      removeFile(target);
    }
    const source: string = `${context.cloudFileDir}/${row.cloudPath}`;
    if (!fileExists(source)) {
      Logger.info('CloudAudio', `cloud file not ready: ${source}`);
      return result;
    }
    try {
      await fileIo.copyFile(source, target);
      const copied: fileIo.Stat = fileIo.statSync(target);
      if (row.sizeBytes > 0 && copied.size !== row.sizeBytes) {
        Logger.info('CloudAudio',
          `cloud file size mismatch: ${source} source=${copied.size} expected=${row.sizeBytes}`);
        removeFile(target);
        return result;
      }
      result.path = target;
      return result;
    } catch (error) {
      const err = error as BusinessError;
      removeFile(target);
      if (err.code === FILE_NO_SPACE_CODE) {
        Logger.warn('CloudAudio', `copy cloud file failed: no space left on device, code=${err.code}`);
        result.storageFull = true;
        return result;
      }
      Logger.warn('CloudAudio', `copy cloud file failed: ${err.code} ${err.message}`);
      return result;
    }
  }

  private extensionOf(uri: string): string {
    const clean: string = uri.split('?')[0];
    const dot: number = clean.lastIndexOf('.');
    if (dot < 0) {
      return 'mp3';
    }
    const ext: string = clean.substring(dot + 1).toLowerCase();
    if (ext.length === 0 || ext.length > 5) {
      return 'mp3';
    }
    for (let i = 0; i < ext.length; i++) {
      const code: number = ext.charCodeAt(i);
      const isDigit: boolean = code >= 48 && code <= 57;
      const isLower: boolean = code >= 97 && code <= 122;
      if (!isDigit && !isLower) {
        return 'mp3';
      }
    }
    return ext;
  }

  private static hash(text: string): string {
    let value: number = 0x811c9dc5;
    for (let i = 0; i < text.length; i++) {
      value = value ^ text.charCodeAt(i);
      value = Math.imul(value, 0x01000193) >>> 0;
    }
    return `${value.toString(16)}_${text.length.toString(16)}`;
  }

}
