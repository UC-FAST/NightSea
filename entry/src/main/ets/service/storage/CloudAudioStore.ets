import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { MS_PER_SECOND } from '../../common/Constants';
import { SongKey } from '../../common/SongKey';
import { CLOUD_AUDIO_DIR_NAME } from '../../common/CloudConstants';
import { ensureDir, fileExists, removeFile } from '../../common/FileUtil';
import { fileExtensionOr } from '../../common/FolderPath';
import { fnv1aString } from '../../common/HashUtil';
import { Song } from '../../model/Song';
import { SongFileRow } from '../../model/SongFileRow';

const FILE_NO_SPACE_CODE: number = 13900025;

/** 待上传的本地音频副本。 */
export class CloudAudioUploadFile {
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
  /** 待上传音频的本地暂存目录。 */
  private cloudUploadStagingDir: string = '';
  /** 云端音频下载后还原到本地曲库的目录（filesDir/cloud_library）。 */
  private cloudLibraryDownloadDir: string = '';

  initDirs(cloudUploadStagingDir: string, cloudLibraryDownloadDir: string): void {
    this.cloudUploadStagingDir = cloudUploadStagingDir;
    this.cloudLibraryDownloadDir = cloudLibraryDownloadDir;
    ensureDir(this.cloudUploadStagingDir);
    ensureDir(this.cloudLibraryDownloadDir);
  }

  /** 删除歌曲后清理其云音频上传副本（上传暂存目录）；云端行由 CloudTableSyncService 独立处理。 */
  removeUploadedAudioCopy(song: Song): void {
    const key: string = SongKey.of(song);
    if (key.length === 0) {
      return;
    }
    removeFile(`${this.cloudUploadStagingDir}/${fnv1aString(key)}.${fileExtensionOr(song.filePath, 'mp3')}`);
  }

  /** 删除 files/cloud_library 下按歌曲 id 保存的下载副本。 */
  removeRestoredAudioCopy(context: common.UIAbilityContext, songId: string,
    fileName: string): boolean {
    const extension: string = fileExtensionOr(fileName, 'mp3');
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
  removeLegacyCloudAudioCache(context: common.UIAbilityContext, song: Song): boolean {
    const key: string = SongKey.of(song);
    if (key.length === 0 || context.cloudFileDir.length > 0) {
      return false;
    }
    const extension: string = fileExtensionOr(song.filePath.length > 0
      ? song.filePath : song.cloudPath, 'mp3');
    if (extension.length === 0) {
      return false;
    }
    const target: string = `${context.cacheDir}/cloud_audio/${fnv1aString(key)}.${extension}`;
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
    song: Song): Promise<CloudAudioUploadFile | undefined> {
    const source: string = song.filePath;
    if (source.length === 0 || !fileExists(source)) {
      return undefined;
    }
    Logger.info('CloudAudio', `cloudFileDir=${context.cloudFileDir}`);
    const cloudDir: string = context.cloudFileDir.length > 0
      ? `${context.cloudFileDir}/${CLOUD_AUDIO_DIR_NAME}` : `${context.filesDir}/cloud_audio`;
    this.cloudUploadStagingDir = cloudDir;
    ensureDir(this.cloudUploadStagingDir);
    try {
      const sourceStat: fileIo.Stat = fileIo.statSync(source);
      const sourceMtime: number = Math.floor(sourceStat.mtime * MS_PER_SECOND);
      const extension: string = fileExtensionOr(source, 'mp3');
      const songKey: string = SongKey.of(song);
      if (songKey.length === 0) {
        return undefined;
      }
      const fileName: string = `${fnv1aString(songKey)}.${extension}`;
      const target: string = `${this.cloudUploadStagingDir}/${fileName}`;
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
      const result: CloudAudioUploadFile = new CloudAudioUploadFile();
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
    if (this.cloudLibraryDownloadDir.length === 0) {
      this.cloudLibraryDownloadDir = `${context.filesDir}/cloud_library`;
      ensureDir(this.cloudLibraryDownloadDir);
    }
    const extension: string = fileExtensionOr(row.fileName, 'mp3');
    const target: string = `${this.cloudLibraryDownloadDir}/${songId}.${extension}`;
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

}
