import { fileIo } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { media } from '@kit.MediaKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { openReadOnly, openReadOnlyCandidates } from '../../common/FileUtil';

/**
 * AVMetadataExtractor 会话：统一文件打开、fdSrc 设置与 extractor/file/PixelMap 释放。
 * 调用方只需关心 metadata()/albumCover()，不再各自处理资源生命周期。
 */
export class AudioMetadataSession {
  private file: fileIo.File | undefined = undefined;
  private extractor: media.AVMetadataExtractor | undefined = undefined;
  private failed: boolean = false;

  static async open(filePath: string): Promise<AudioMetadataSession | undefined> {
    if (filePath.length === 0) {
      return undefined;
    }
    return await AudioMetadataSession.openFromFile(() => openReadOnly(filePath));
  }

  static async openFirst(candidates: string[]): Promise<AudioMetadataSession | undefined> {
    return await AudioMetadataSession.openFromFile(() => openReadOnlyCandidates(candidates));
  }

  /** 远端 HTTP/HTTPS 源：不落盘，由系统提取器按需读取网络元数据。 */
  static async openUrl(url: string, headers: Record<string, string>):
    Promise<AudioMetadataSession | undefined> {
    if (url.length === 0) {
      return undefined;
    }
    let extractor: media.AVMetadataExtractor | undefined = undefined;
    try {
      extractor = await media.createAVMetadataExtractor();
      extractor.setUrlSource(url, headers);
      const session: AudioMetadataSession = new AudioMetadataSession();
      session.extractor = extractor;
      return session;
    } catch (err) {
      Logger.warn('AudioMeta', `open url failed: ${(err as BusinessError).message}`);
      if (extractor !== undefined) {
        try {
          await extractor.release();
        } catch (releaseErr) { // silent-ok: 打开 URL 失败时释放 extractor 失败可忽略
        }
      }
      return undefined;
    }
  }

  private static async openFromFile(open: () => fileIo.File):
    Promise<AudioMetadataSession | undefined> {
    let file: fileIo.File | undefined = undefined;
    let extractor: media.AVMetadataExtractor | undefined = undefined;
    try {
      file = open();
      const stat: fileIo.Stat = fileIo.statSync(file.fd);
      if (stat.size <= 0) {
        fileIo.closeSync(file);
        return undefined;
      }
      extractor = await media.createAVMetadataExtractor();
      extractor.fdSrc = { fd: file.fd, offset: 0, length: stat.size };
      const session: AudioMetadataSession = new AudioMetadataSession();
      session.file = file;
      session.extractor = extractor;
      return session;
    } catch (err) {
      Logger.warn('AudioMeta', `open failed: ${(err as BusinessError).message}`);
      if (extractor !== undefined) {
        try {
          await extractor.release();
        } catch (releaseErr) { // silent-ok: 打开失败时释放 extractor 失败可忽略
        }
      }
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (closeErr) { // silent-ok: 打开失败时关闭文件句柄失败可忽略
        }
      }
      return undefined;
    }
  }

  async metadata(timeoutMs: number = 0): Promise<media.AVMetadata | undefined> {
    const extractor: media.AVMetadataExtractor | undefined = this.extractor;
    if (extractor === undefined) {
      return undefined;
    }
    try {
      return timeoutMs > 0
        ? await extractor.fetchMetadataWithTimeout(timeoutMs)
        : await extractor.fetchMetadata();
    } catch (err) {
      this.failed = true;
      Logger.warn('AudioMeta', `metadata failed: ${(err as BusinessError).message}`);
      return undefined;
    }
  }

  /** 上一次 metadata() 是否因异常失败（区别于正常返回 undefined）。 */
  metadataFailed(): boolean {
    return this.failed;
  }

  async albumCover(): Promise<image.PixelMap | undefined> {
    const extractor: media.AVMetadataExtractor | undefined = this.extractor;
    if (extractor === undefined) {
      return undefined;
    }
    try {
      return await extractor.fetchAlbumCover();
    } catch (err) {
      Logger.info('AudioMeta', 'no embedded cover');
      return undefined;
    }
  }

  async release(): Promise<void> {
    const extractor: media.AVMetadataExtractor | undefined = this.extractor;
    const file: fileIo.File | undefined = this.file;
    this.extractor = undefined;
    this.file = undefined;
    if (extractor !== undefined) {
      try {
        await extractor.release();
      } catch (err) { // silent-ok: 释放元数据解析器失败不影响主流程
      }
    }
    if (file !== undefined) {
      try {
        fileIo.closeSync(file);
      } catch (err) { // silent-ok: 关闭元数据文件句柄失败不影响主流程
      }
    }
  }

  static async releaseCover(pixelMap: image.PixelMap | undefined): Promise<void> {
    if (pixelMap === undefined) {
      return;
    }
    try {
      await pixelMap.release();
    } catch (err) { // silent-ok: 释放封面 PixelMap 失败不影响主流程
    }
  }
}
