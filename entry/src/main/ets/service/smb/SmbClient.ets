import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { removeFileQuiet } from '../../common/FileUtil';
import { SmbRawEntry, SmbRootTarget, smbEntriesFromNative, smbErrorKindForNativeCode, smbRemotePath, smbRootTarget } from '../../common/SmbRules';
import {
  DEFAULT_SMB_PORT,
  NasConnection,
  NasEntry,
  NasError,
  NasErrorKind
} from '../../model/NasConnection';
import type { SmbNativeEntry, SmbOpenFileResult } from 'libnightsea_smb.so';
import { loadSmbNative, SmbNativeModule } from './SmbNativeLoader';

const SMB_CHUNK_SIZE: number = 256 * 1024;
const SMB_CONNECT_TIMEOUT_SEC: number = 15;
const SMB_CLEANUP_DELAY_MS: number = 1000;

function smbNativeErrorToWebDav(err: BusinessError): NasError {
  const numericCode: number = Number(err.code);
  const detail: string = typeof err.message === 'string' ? err.message : '';
  return new NasError(smbErrorKindForNativeCode(numericCode), detail);
}

/** SMB 单连接客户端：libsmb2 原生桥封装，密码仅在内存中使用，不写日志。 */
export class SmbClient {
  private readonly connection: NasConnection;
  private password: string;
  private readonly root: SmbRootTarget | undefined;
  private handle: number = -1;
  private closed: boolean = false;
  private nativeModule: SmbNativeModule | undefined = undefined;

  constructor(connection: NasConnection, password: string) {
    this.connection = connection;
    this.password = password;
    this.root = smbRootTarget(connection.rootPath);
  }

  private rootTarget(): SmbRootTarget {
    const target: SmbRootTarget | undefined = this.root;
    if (target === undefined) {
      throw new NasError(NasErrorKind.NOT_FOUND,
        'smb root path must contain a share name');
    }
    return target;
  }

  private ensureConnected(): void {
    if (this.closed) {
      throw new NasError(NasErrorKind.CANCELLED, 'smb client closed');
    }
    if (this.handle < 0) {
      throw new NasError(NasErrorKind.PROTOCOL, 'smb client not connected');
    }
  }

  private mapError(err: Object): NasError {
    if (err instanceof NasError) {
      return err;
    }
    return smbNativeErrorToWebDav(err as BusinessError);
  }

  private requireNative(): SmbNativeModule {
    if (this.nativeModule !== undefined) {
      return this.nativeModule;
    }
    const native: SmbNativeModule = loadSmbNative();
    this.nativeModule = native;
    return native;
  }

  async connect(): Promise<void> {
    if (this.closed) {
      throw new NasError(NasErrorKind.CANCELLED, 'smb client closed');
    }
    if (this.handle >= 0) {
      return;
    }
    const target: SmbRootTarget = this.rootTarget();
    const port: number = Number.isFinite(this.connection.port) && this.connection.port > 0
      ? Math.floor(this.connection.port) : DEFAULT_SMB_PORT;
    try {
      const native: SmbNativeModule = this.requireNative();
      const connectedHandle: number = await native.connect(
        this.connection.host, port, this.connection.username, this.password,
        target.share, target.basePath, SMB_CONNECT_TIMEOUT_SEC);
      if (this.closed) {
        native.close(connectedHandle).catch((err: BusinessError) => { // silent-ok: 连接关闭竞态清理失败不影响取消结果
        });
        throw new NasError(NasErrorKind.CANCELLED, 'smb client closed');
      }
      this.handle = connectedHandle;
    } catch (err) {
      throw this.mapError(err as Object);
    }
  }

  async list(logicalPath: string): Promise<NasEntry[]> {
    this.ensureConnected();
    const target: SmbRootTarget = this.rootTarget();
    const remotePath: string = smbRemotePath(target.basePath, logicalPath);
    try {
      const native: SmbNativeModule = this.requireNative();
      const nativeEntries: SmbNativeEntry[] = await native.list(this.handle, remotePath);
      const rawEntries: SmbRawEntry[] = [];
      for (let i = 0; i < nativeEntries.length; i++) {
        const nativeEntry: SmbNativeEntry = nativeEntries[i];
        const raw: SmbRawEntry = new SmbRawEntry();
        raw.name = typeof nativeEntry.name === 'string' ? nativeEntry.name : '';
        raw.isDirectory = nativeEntry.isDirectory === true;
        raw.size = Number.isFinite(nativeEntry.size) ? nativeEntry.size : 0;
        raw.modifiedAtSec = Number.isFinite(nativeEntry.modifiedAtSec) ? nativeEntry.modifiedAtSec : 0;
        rawEntries.push(raw);
      }
      return smbEntriesFromNative(rawEntries, logicalPath);
    } catch (err) {
      throw this.mapError(err as Object);
    }
  }

  /** 打开远端文件供本机 HTTP 桥接按需分块读取；返回原生文件句柄与大小。 */
  async openStream(remotePath: string): Promise<SmbOpenFileResult> {
    this.ensureConnected();
    const target: SmbRootTarget = this.rootTarget();
    const smbPath: string = smbRemotePath(target.basePath, remotePath);
    try {
      const native: SmbNativeModule = this.requireNative();
      return await native.openRead(this.handle, smbPath);
    } catch (err) {
      throw this.mapError(err as Object);
    }
  }

  /** 按偏移读取流式数据块；原生会按 maxReadSize 截断，调用方需按实际返回长度推进。 */
  async readStream(fileHandle: number, offset: number, length: number): Promise<ArrayBuffer> {
    this.ensureConnected();
    if (!Number.isFinite(length) || length <= 0) {
      return new ArrayBuffer(0);
    }
    const count: number = Math.max(0, Math.floor(length));
    if (!Number.isFinite(offset) || offset < 0) {
      throw new NasError(NasErrorKind.PROTOCOL, 'invalid smb stream offset');
    }
    try {
      const native: SmbNativeModule = this.requireNative();
      return await native.read(fileHandle, Math.floor(offset), count);
    } catch (err) {
      throw this.mapError(err as Object);
    }
  }

  async closeStream(fileHandle: number): Promise<void> {
    const native: SmbNativeModule = this.requireNative();
    try {
      await native.closeFile(fileHandle);
    } catch (err) {
      throw this.mapError(err as Object);
    }
  }

  async download(entry: NasEntry, destPath: string,
    onProgress: (received: number, total: number) => void,
    isCancelled: () => boolean): Promise<number> {
    this.ensureConnected();
    if (isCancelled()) {
      throw new NasError(NasErrorKind.CANCELLED, 'download cancelled');
    }
    const target: SmbRootTarget = this.rootTarget();
    const remotePath: string = smbRemotePath(target.basePath, entry.path);
    let fileHandle: number = -1;
    let localFile: fileIo.File | undefined = undefined;
    let openedSize: number = 0;
    let received: number = 0;
    let completed: boolean = false;
    let native: SmbNativeModule | undefined = undefined;
    try {
      const activeNative: SmbNativeModule = this.requireNative();
      native = activeNative;
      const opened: SmbOpenFileResult = await activeNative.openRead(this.handle, remotePath);
      fileHandle = opened.fileHandle;
      openedSize = Number.isFinite(opened.size) && opened.size > 0 ? Math.floor(opened.size) : 0;
      const total: number = openedSize > 0 ? openedSize : (entry.size > 0 ? entry.size : 0);
      localFile = fileIo.openSync(destPath,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      onProgress(0, total);
      while (total <= 0 || received < total) {
        if (this.closed || isCancelled()) {
          throw new NasError(NasErrorKind.CANCELLED, 'download cancelled');
        }
        const buffer: ArrayBuffer = await activeNative.read(fileHandle, received, SMB_CHUNK_SIZE);
        if (buffer.byteLength === 0) {
          break;
        }
        let writtenTotal: number = 0;
        while (writtenTotal < buffer.byteLength) {
          const chunk: ArrayBuffer = writtenTotal === 0 ? buffer : buffer.slice(writtenTotal);
          const written: number = fileIo.writeSync(localFile.fd, chunk);
          if (written <= 0) {
            throw new NasError(NasErrorKind.IO, 'write local file failed');
          }
          writtenTotal += written;
        }
        received += buffer.byteLength;
        onProgress(received, total > 0 ? total : received);
      }
      completed = true;
      return received;
    } catch (err) {
      removeFileQuiet(destPath);
      throw this.mapError(err as Object);
    } finally {
      if (fileHandle >= 0 && native !== undefined) {
        try {
          await native.closeFile(fileHandle);
        } catch (err) { // silent-ok: 下载收尾关闭 SMB 句柄失败不影响已完成的本地写入
        }
      }
      if (localFile !== undefined) {
        try {
          fileIo.closeSync(localFile);
        } catch (err) { // silent-ok: 关闭本地下载文件失败不影响结果
        }
      }
      if (!completed) {
        removeFileQuiet(destPath);
      }
    }
  }

  async putFile(remotePath: string, file: fileIo.File, contentLength: number, contentType: string,
    onProgress: (sent: number, total: number) => void,
    isCancelled: () => boolean): Promise<void> {
    this.ensureConnected();
    if (isCancelled()) {
      throw new NasError(NasErrorKind.CANCELLED, 'put cancelled');
    }
    const target: SmbRootTarget = this.rootTarget();
    const smbPath: string = smbRemotePath(target.basePath, remotePath);
    const cleanupConnection: NasConnection = this.connection;
    const cleanupPassword: string = this.password;
    let remoteOpened: boolean = false;
    let fileHandle: number = -1;
    let native: SmbNativeModule | undefined = undefined;
    try {
      const activeNative: SmbNativeModule = this.requireNative();
      native = activeNative;
      fileHandle = await activeNative.openWrite(this.handle, smbPath);
      remoteOpened = true;
      let offset: number = 0;
      onProgress(0, contentLength);
      while (offset < contentLength) {
        if (this.closed || isCancelled()) {
          throw new NasError(NasErrorKind.CANCELLED, 'put cancelled');
        }
        const wanted: number = Math.min(SMB_CHUNK_SIZE, contentLength - offset);
        const buffer: ArrayBuffer = new ArrayBuffer(wanted);
        const read: number = fileIo.readSync(file.fd, buffer, { offset: offset, length: wanted });
        if (read <= 0) {
          throw new NasError(NasErrorKind.IO, 'read local upload file failed');
        }
        const chunk: ArrayBuffer = read === wanted ? buffer : buffer.slice(0, read);
        let writtenInChunk: number = 0;
        while (writtenInChunk < chunk.byteLength) {
          if (this.closed || isCancelled()) {
            throw new NasError(NasErrorKind.CANCELLED, 'put cancelled');
          }
          const payload: ArrayBuffer = writtenInChunk === 0 ? chunk : chunk.slice(writtenInChunk);
          const written: number = await activeNative.write(fileHandle, offset + writtenInChunk, payload);
          if (written <= 0) {
            throw new NasError(NasErrorKind.IO, 'smb write made no progress');
          }
          writtenInChunk += written;
          onProgress(offset + writtenInChunk, contentLength);
        }
        offset += read;
      }
      const handleToClose: number = fileHandle;
      fileHandle = -1;
      await activeNative.closeFile(handleToClose);
      remoteOpened = false;
    } catch (err) {
      if (remoteOpened) {
        SmbClient.scheduleCleanup(cleanupConnection, cleanupPassword, remotePath);
      }
      throw this.mapError(err as Object);
    } finally {
      if (fileHandle >= 0 && native !== undefined) {
        try {
          await native.closeFile(fileHandle);
        } catch (err) { // silent-ok: 上传失败后的 SMB 句柄关闭失败不影响主错误
        }
      }
    }
  }

  async moveFile(sourcePath: string, destPath: string): Promise<void> {
    this.ensureConnected();
    const target: SmbRootTarget = this.rootTarget();
    const source: string = smbRemotePath(target.basePath, sourcePath);
    const dest: string = smbRemotePath(target.basePath, destPath);
    try {
      const native: SmbNativeModule = this.requireNative();
      await native.rename(this.handle, source, dest);
    } catch (err) {
      const mapped: NasError = this.mapError(err as Object);
      if (mapped.kind === NasErrorKind.PROTOCOL) {
        throw new NasError(NasErrorKind.PROTOCOL, `rename exists: ${mapped.detail}`);
      }
      throw mapped;
    }
  }

  async createDirectory(remotePath: string): Promise<boolean> {
    this.ensureConnected();
    const target: SmbRootTarget = this.rootTarget();
    const smbPath: string = smbRemotePath(target.basePath, remotePath);
    try {
      const native: SmbNativeModule = this.requireNative();
      return await native.mkdir(this.handle, smbPath);
    } catch (err) {
      throw this.mapError(err as Object);
    }
  }

  async deleteFile(logicalPath: string): Promise<void> {
    this.ensureConnected();
    const target: SmbRootTarget = this.rootTarget();
    const smbPath: string = smbRemotePath(target.basePath, logicalPath);
    try {
      const native: SmbNativeModule = this.requireNative();
      await native.unlink(this.handle, smbPath);
    } catch (err) {
      throw this.mapError(err as Object);
    }
  }

  private static scheduleCleanup(connection: NasConnection, password: string,
    remotePath: string): void {
    const cleanup: SmbClient = new SmbClient(connection, password);
    setTimeout(() => {
      cleanup.connect().then((): Promise<void> => {
        return cleanup.deleteFile(remotePath);
      }).catch(() => { // silent-ok: 临时文件清理失败不影响上传结果
        Logger.warn('Smb', 'cleanup temp file failed');
      }).finally(() => {
        cleanup.close();
      });
    }, SMB_CLEANUP_DELAY_MS);
  }

  /** 上传取消/失败后的 best-effort 远端临时文件清理；即使主客户端随后关闭也执行一次。 */
  scheduleDeleteRemoteFile(remotePath: string): void {
    if (this.root === undefined) {
      return;
    }
    SmbClient.scheduleCleanup(this.connection, this.password, remotePath);
  }

  isClosed(): boolean {
    return this.closed;
  }

  close(): void {
    if (this.closed) {
      return;
    }
    this.closed = true;
    const handle: number = this.handle;
    this.handle = -1;
    const native: SmbNativeModule | undefined = this.nativeModule;
    this.nativeModule = undefined;
    if (handle >= 0 && native !== undefined) {
      native.close(handle).catch((err: BusinessError) => { // silent-ok: 客户端关闭失败仅影响原生会话回收
        Logger.warn('Smb', 'close session failed');
      });
    }
  }
}
