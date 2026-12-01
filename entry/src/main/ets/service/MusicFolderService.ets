import { MS_PER_SECOND } from '../common/Constants';
import { FINGERPRINT_BLOCK, fingerprintKey, sampleOffsets } from '../common/FingerprintSampling';
import {
  displayUserPath as displayUserPathPure,
  ensureTrailingSlash as ensureTrailingSlashPure,
  folderName as folderNamePure,
  isAudioPath,
  joinUri as joinUriPure,
  normalizeRelative as normalizeRelativePure,
  stripExtension as stripExtensionPure
} from '../common/FolderPath';
import { pathKeyOf } from '../common/PathKey';
import { common } from '@kit.AbilityKit';
import { taskpool } from '@kit.ArkTS';
import { fileIo, fileShare, fileUri, hash, picker } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { computeFingerprintTask } from './fingerprint/FingerprintTask';
/** 文件系统 ENOENT：文件确实不存在（区别于权限不足等其它错误）。 */
const FS_ERROR_NOT_FOUND: number = 13900002;
/** 音频内容指纹：文件大小 + 多点采样 SHA-256，用于跨路径内容去重。 */
export class AudioFingerprint {
  size: number = 0;
  /** `v1:<size>:<sha256-hex>`；空串表示无法读取或计算失败。 */
  key: string = '';
}

/** 扫描到的一个音频文件及其同目录歌词文件。 */
export class ScannedAudio {
  /** 音频文件的完整 URI。 */
  uri: string = '';
  /** 列表分组使用的文件夹名：子目录取第一级目录名，根目录取所选文件夹名。 */
  folderName: string = '';
  /** 同名 .lrc 的完整 URI，没有则为空串。 */
  lrcUri: string = '';
  /** 源文件大小与修改时间，用于判断同路径文件是否发生变化。 */
  sourceSize: number = 0;
  sourceModifiedAt: number = 0;
}

/** 扫描结果。ok=false 表示目录不可读（权限失效等），此时不能据此移除已有歌曲。 */
export class FolderScanResult {
  ok: boolean = false;
  items: ScannedAudio[] = [];
  error: string = '';
}

/**
 * 音乐文件夹能力封装：
 * - 选择文件夹（API 26 起手机支持 FOLDER 模式）
 * - 持久化 / 激活 Picker 授权
 * - 递归扫描音频与同名 .lrc
 */
export class MusicFolderService {
  /** 当前设备是否支持选择文件夹。 */
  static canPickFolder(): boolean {
    try {
      return canIUse('SystemCapability.FileManagement.UserFileService.FolderSelection');
    } catch (err) {
      return false;
    }
  }

  /** 拉起系统文件选择器选择一个文件夹，取消时返回空串。 */
  static async pickFolder(context: common.UIAbilityContext): Promise<string> {
    const options = new picker.DocumentSelectOptions();
    options.selectMode = picker.DocumentSelectMode.FOLDER;
    const viewPicker = new picker.DocumentViewPicker(context);
    const uris: string[] = await viewPicker.select(options);
    return uris.length > 0 ? uris[0] : '';
  }

  /** 持久化文件夹授权，重启后仍可访问。 */
  static async persistPermission(uri: string): Promise<boolean> {
    try {
      if (!canIUse('SystemCapability.FileManagement.AppFileService.FolderAuthorization')) {
        return false;
      }
      const policy: fileShare.PolicyInfo = {
        uri: uri,
        operationMode: fileShare.OperationMode.READ_MODE
      };
      await fileShare.persistPermission([policy]);
      return true;
    } catch (err) {
      Logger.warn('Folder', `persist permission failed: ${(err as BusinessError).message}`);
      return false;
    }
  }

  /** 释放已持久化的文件夹授权；失败只记录日志。 */
  static async revokePermission(uri: string): Promise<void> {
    try {
      if (!canIUse('SystemCapability.FileManagement.AppFileService.FolderAuthorization')) {
        return;
      }
      const policy: fileShare.PolicyInfo = {
        uri: uri,
        operationMode: fileShare.OperationMode.READ_MODE
      };
      await fileShare.revokePermission([policy]);
    } catch (err) {
      Logger.warn('Folder', `revoke permission failed: ${(err as BusinessError).message}`);
    }
  }

  /** 激活已持久化的文件夹授权，启动同步前调用。 */
  static async activatePermission(uri: string): Promise<boolean> {
    try {
      if (!canIUse('SystemCapability.FileManagement.AppFileService.FolderAuthorization')) {
        return false;
      }
      const policy: fileShare.PolicyInfo = {
        uri: uri,
        operationMode: fileShare.OperationMode.READ_MODE
      };
      await fileShare.activatePermission([policy]);
      return true;
    } catch (err) {
      Logger.warn('Folder', `activate permission failed: ${(err as BusinessError).message}`);
      return false;
    }
  }

  /** 递归扫描文件夹，音频与同名 .lrc 按相对路径配对。 */
  static async scan(uri: string): Promise<FolderScanResult> {
    const result = new FolderScanResult();
    let names: string[] = [];
    const candidates: string[] = [uri];
    const openPath: string = MusicFolderService.resolveFolderPath(uri);
    if (openPath.length > 0 && candidates.indexOf(openPath) < 0) {
      candidates.push(openPath);
    }
    const uriPath: string = MusicFolderService.pathFromUri(uri);
    if (uriPath.length > 0 && candidates.indexOf(uriPath) < 0) {
      candidates.push(uriPath);
    }

    // listFile 官方只承诺沙箱路径；依次尝试 URI、openSync 路径、FileUri 路径。
    const errors: string[] = [];
    for (let i = 0; i < candidates.length; i++) {
      try {
        const listed: string[] = await fileIo.listFile(candidates[i], { recursion: true });
        result.ok = true;
        if (listed.length > names.length) {
          names = listed;
        }
        if (names.length > 0) {
          break;
        }
      } catch (err) {
        const message: string = (err as BusinessError).message;
        errors.push(message);
        Logger.warn('Folder', `list failed at ${candidates[i]}: ${message}`);
      }
    }
    if (!result.ok) {
      result.error = errors.join('; ');
      Logger.warn('Folder', `list files failed: ${result.error}`);
      return result;
    }
    if (names.length === 0) {
      Logger.warn('Folder', `list returned empty for ${uri}`);
    }

    const audioNames: string[] = [];
    const lrcNames: string[] = [];
    for (let i = 0; i < names.length; i++) {
      const lower: string = names[i].toLowerCase();
      if (lower.endsWith('.lrc')) {
        lrcNames.push(names[i]);
      } else if (isAudioPath(lower)) {
        audioNames.push(names[i]);
      }
    }

    const lrcMap: Map<string, string> = new Map<string, string>();
    for (let i = 0; i < lrcNames.length; i++) {
      const relative: string = normalizeRelativePure(lrcNames[i]);
      lrcMap.set(stripExtensionPure(relative).toLowerCase(), joinUriPure(uri, relative));
    }

    const rootName: string = MusicFolderService.folderName(uri);
    let matched: number = 0;
    for (let i = 0; i < audioNames.length; i++) {
      const relative: string = normalizeRelativePure(audioNames[i]);
      const item = new ScannedAudio();
      item.uri = joinUriPure(uri, relative);
      const sourceStat: fileIo.Stat | undefined = await MusicFolderService.statSourceAsync(item.uri);
      if (sourceStat !== undefined) {
        item.sourceSize = sourceStat.size;
        item.sourceModifiedAt = sourceStat.mtime * MS_PER_SECOND;
      }
      const slash: number = relative.indexOf('/');
      item.folderName = slash > 0 ? relative.substring(0, slash) : rootName;
      const lrc: string | undefined = lrcMap.get(stripExtensionPure(relative).toLowerCase());
      item.lrcUri = lrc !== undefined ? lrc : '';
      if (lrc !== undefined) {
        matched++;
      }
      result.items.push(item);
    }
    Logger.info('Folder', `scan done: audio=${audioNames.length}, lrc=${lrcNames.length}, matched=${matched}`);
    return result;
  }

  /** 读取源文件的 size/mtime；异步执行，避免扫描大目录时逐文件阻塞 UI 线程。 */
  private static async statSourceAsync(uri: string): Promise<fileIo.Stat | undefined> {
    let file: fileIo.File | undefined = undefined;
    try {
      file = await fileIo.open(uri, fileIo.OpenMode.READ_ONLY);
      return await fileIo.stat(file.fd);
    } catch (err) {
      return undefined;
    } finally {
      if (file !== undefined) {
        try {
          await fileIo.close(file);
        } catch (err) { // silent-ok: 关闭只读文件句柄失败不影响 stat 结果
        }
      }
    }
  }

  /**
   * 计算音频内容指纹：文件大小 + 头/1/4/1/2/3/4/尾多点采样 SHA-256。
   * 只按需读取最多 5×64KB，用于跨路径内容去重；读取失败时返回空 key。
   * 优先在 TaskPool 中执行；启动或执行失败时回退到主线程实现。
   */
  static async fingerprint(uri: string): Promise<AudioFingerprint> {
    const candidates: string[] = MusicFolderService.fingerprintCandidates(uri);
    try {
      const output: Object = await taskpool.execute(computeFingerprintTask, candidates);
      const parsed: AudioFingerprint | undefined =
        MusicFolderService.parseFingerprintResult(output as string);
      if (parsed !== undefined) {
        return parsed;
      }
      Logger.warn('Folder', 'fingerprint task returned invalid result');
    } catch (err) {
      Logger.warn('Folder', `taskpool fingerprint failed: ${(err as BusinessError).message}`);
    }
    return MusicFolderService.fingerprintLocal(uri);
  }

  private static fingerprintCandidates(uri: string): string[] {
    const candidates: string[] = [uri];
    if (uri.startsWith('file://')) {
      try {
        const path: string = new fileUri.FileUri(uri).path;
        if (path.length > 0 && path !== uri) {
          candidates.push(path);
        }
      } catch (err) { // silent-ok: FileUri 解析失败时只用原始 URI 候选
      }
    }
    return candidates;
  }

  private static parseFingerprintResult(encoded: string): AudioFingerprint | undefined {
    const separator: number = encoded.indexOf('|');
    if (separator < 0) {
      return undefined;
    }
    const size: number = Number(encoded.substring(0, separator));
    if (!Number.isFinite(size) || size < 0) {
      return undefined;
    }
    const result: AudioFingerprint = new AudioFingerprint();
    result.size = size;
    result.key = encoded.substring(separator + 1);
    return result;
  }

  /** 主线程回退实现：与 TaskPool 版本保持相同采样与编码。 */
  private static async fingerprintLocal(uri: string): Promise<AudioFingerprint> {
    const result: AudioFingerprint = new AudioFingerprint();
    let file: fileIo.File | undefined = undefined;
    try {
      file = MusicFolderService.openReadOnly(uri);
      const stat: fileIo.Stat = fileIo.statSync(file.fd);
      result.size = stat.size;
      if (stat.size <= 0) {
        return result;
      }
      const hasher: hash.HashStream = hash.createHash('sha256');
      const offsets: number[] = sampleOffsets(stat.size, FINGERPRINT_BLOCK);
      let sampled: boolean = false;
      for (let i = 0; i < offsets.length; i++) {
        const offset: number = offsets[i];
        const length: number = Math.min(FINGERPRINT_BLOCK, stat.size - offset);
        if (length <= 0) {
          continue;
        }
        const buffer: ArrayBuffer = new ArrayBuffer(length);
        const read: number = await fileIo.read(file.fd, buffer, { offset: offset, length: length });
        if (read <= 0) {
          continue;
        }
        hasher.update(read === length ? buffer : buffer.slice(0, read));
        sampled = true;
      }
      if (!sampled) {
        return result;
      }
      result.key = fingerprintKey(stat.size, hasher.digest());
      return result;
    } catch (err) {
      Logger.warn('Folder', `fingerprint failed: ${(err as BusinessError).message}`);
      result.key = '';
      return result;
    } finally {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (err) { // silent-ok: 关闭指纹采样文件句柄失败不影响结果
        }
      }
    }
  }

  /**
   * 只读打开文件：URI 直接打开失败时退回 FileUri 解析出的真实路径。
   * @throws { BusinessError } 文件无法以只读方式打开时抛出。
   */
  private static openReadOnly(source: string): fileIo.File {
    try {
      return fileIo.openSync(source, fileIo.OpenMode.READ_ONLY);
    } catch (err) {
      let path: string = '';
      if (source.startsWith('file://')) {
        try {
          path = new fileUri.FileUri(source).path;
        } catch (parseErr) {
          path = '';
        }
      }
      if (path.length > 0 && path !== source) {
        return fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
      }
      throw new Error((err as BusinessError).message);
    }
  }

  /** 源文件是否确定已不存在：仅 ENOENT 返回 true；权限不足等其它错误按"未知"处理。 */
  static isSourceMissing(uri: string): boolean {
    if (uri.length === 0) {
      return false;
    }
    let file: fileIo.File | undefined = undefined;
    try {
      file = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      return false;
    } catch (err) {
      const firstCode: number = (err as BusinessError).code;
      let path: string = '';
      if (uri.startsWith('file://')) {
        try {
          path = new fileUri.FileUri(uri).path;
        } catch (parseErr) {
          path = '';
        }
      }
      if (path.length > 0 && path !== uri) {
        let fallback: fileIo.File | undefined = undefined;
        try {
          fallback = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
          return false;
        } catch (pathErr) {
          return (pathErr as BusinessError).code === FS_ERROR_NOT_FOUND;
        } finally {
          if (fallback !== undefined) {
            try {
              fileIo.closeSync(fallback);
            } catch (closeErr) { // silent-ok: 关闭探测句柄失败不影响存在性判断
            }
          }
        }
      }
      return firstCode === FS_ERROR_NOT_FOUND;
    } finally {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (closeErr) { // silent-ok: 关闭探测句柄失败不影响存在性判断
        }
      }
    }
  }

  /** 生成跨 Picker 会话稳定的文件身份键，用于导入去重。 */
  static dedupKey(uri: string): string {
    return pathKeyOf(uri);
  }

  /** 将用户目录文件 URI/路径转为 ~/ 相对路径；非用户路径原样返回。 */
  static displayUserPath(path: string): string {
    return displayUserPathPure(path);
  }

  /** 目录展示路径补结尾 /；空路径和已有结尾斜杠保持不变。 */
  static ensureTrailingSlash(path: string): string {
    return ensureTrailingSlashPure(path);
  }

  /** 设置页副标题：解码后的展示路径；用户目录路径显示为 ~/ 相对路径。 */
  static folderPathLabel(uri: string): string {
    let key: string = MusicFolderService.dedupKey(uri);
    try {
      key = decodeURIComponent(key);
    } catch (err) { // silent-ok: 编码异常时保留原值
    }
    const display: string = MusicFolderService.displayUserPath(key);
    return display.length > 0
      ? MusicFolderService.ensureTrailingSlash(display)
      : MusicFolderService.folderName(uri);
  }

  /** 取 URI 最后一段作为文件夹显示名。 */
  static folderName(uri: string): string {
    return folderNamePure(uri);
  }

  /** 将文件夹 URI 解析为文件系统路径；解析失败返回空串。 */
  private static resolveFolderPath(uri: string): string {
    let file: fileIo.File | undefined = undefined;
    try {
      file = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      const path: string = file.path;
      if (path.length > 0) {
        return path;
      }
    } catch (err) {
      Logger.warn('Folder', `open folder uri failed: ${(err as BusinessError).message}`);
    } finally {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (closeErr) {
          Logger.warn('Folder', `close folder failed: ${(closeErr as BusinessError).message}`);
        }
      }
    }
    return MusicFolderService.pathFromUri(uri);
  }

  /** 文档 URI → 文件系统路径；不保证结果一定可访问，由调用方逐个尝试。 */
  private static pathFromUri(uri: string): string {
    try {
      const parsed: fileUri.FileUri = new fileUri.FileUri(uri);
      return parsed.path;
    } catch (err) {
      Logger.warn('Folder', `parse folder uri failed: ${(err as BusinessError).message}`);
      return '';
    }
  }

}
