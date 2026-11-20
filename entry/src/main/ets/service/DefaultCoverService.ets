import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { LengthMetricsUnit } from '@kit.ArkUI';
import { Logger } from '../common/Logger';

const DEFAULT_COVER_SIZE: number = 1024;
const DEFAULT_COVER_FILE: string = 'default_cover_v2.png';
const LEGACY_COVER_FILE: string = 'default_cover_v1.png';
/** 源 SVG：viewBox 1024，路径整体 scale(0.85)，描边宽 84。 */
const WAVE_STROKE_WIDTH: number = 84 * 0.85;

/**
 * 无封面歌曲的默认封面：黑底白色发光声波。
 * 用 OffscreenCanvas 在运行时绘制，避免把默认封面作为图片资源打包；
 * 同时导出 PNG 到 filesDir，供桌卡片进程通过 formImages 读取。
 */
export class DefaultCoverService {
  private static readonly instance: DefaultCoverService = new DefaultCoverService();

  static getInstance(): DefaultCoverService {
    return DefaultCoverService.instance;
  }

  /** 桌面卡片进程与主应用共享 filesDir；路径保持稳定，便于快照与 formImages 复用。 */
  static defaultPngPath(context: common.Context): string {
    return `${context.filesDir}/${DEFAULT_COVER_FILE}`;
  }

  private pixelMap: image.PixelMap | undefined = undefined;
  private loadPromise: Promise<image.PixelMap | undefined> | undefined = undefined;
  private pngPromise: Promise<string> | undefined = undefined;

  async loadPixelMap(): Promise<image.PixelMap | undefined> {
    if (this.pixelMap !== undefined) {
      return this.pixelMap;
    }
    if (this.loadPromise !== undefined) {
      return this.loadPromise;
    }
    this.loadPromise = this.generatePixelMap();
    try {
      return await this.loadPromise;
    } finally {
      this.loadPromise = undefined;
    }
  }

  /** 确保默认封面 PNG 已写入 filesDir；失败返回空串，卡片走纯色/渐变兜底。 */
  async ensurePngFile(context: common.Context): Promise<string> {
    const path: string = DefaultCoverService.defaultPngPath(context);
    const legacy: string = `${context.filesDir}/${LEGACY_COVER_FILE}`;
    if (this.fileExists(path)) {
      // 新图已就绪后再清理旧版本，避免旧快照短暂指向不存在的文件。
      this.removeFile(legacy);
      return path;
    }
    if (this.pngPromise !== undefined) {
      return this.pngPromise;
    }
    this.pngPromise = this.writePng(path);
    try {
      const result: string = await this.pngPromise;
      if (result.length > 0) {
        this.removeFile(legacy);
      }
      return result;
    } finally {
      this.pngPromise = undefined;
    }
  }

  private async generatePixelMap(): Promise<image.PixelMap | undefined> {
    try {
      const settings: RenderingContextSettings = new RenderingContextSettings(true);
      const context: OffscreenCanvasRenderingContext2D =
        new OffscreenCanvasRenderingContext2D(DEFAULT_COVER_SIZE, DEFAULT_COVER_SIZE,
          settings, LengthMetricsUnit.PX);
      this.draw(context);
      const pixelMap: image.PixelMap =
        context.getPixelMap(0, 0, DEFAULT_COVER_SIZE, DEFAULT_COVER_SIZE);
      this.pixelMap = pixelMap;
      return pixelMap;
    } catch (err) {
      Logger.warn('DefaultCover', `draw failed: ${(err as BusinessError).message}`);
      return undefined;
    }
  }

  private draw(context: OffscreenCanvasRenderingContext2D): void {
    context.fillStyle = '#000000';
    context.fillRect(0, 0, DEFAULT_COVER_SIZE, DEFAULT_COVER_SIZE);

    context.lineCap = 'round';
    context.lineJoin = 'round';
    context.strokeStyle = '#FFFFFF';
    context.lineWidth = WAVE_STROKE_WIDTH;
    this.traceWave(context);
    context.stroke();
  }

  /**
   * 直接按源 SVG 绘制：
   * path 原始坐标经 translate(512 512) scale(0.85) translate(-512 -512) 变换。
   */
  private traceWave(context: OffscreenCanvasRenderingContext2D): void {
    context.beginPath();
    context.moveTo(308, 512);
    context.bezierCurveTo(376, 376, 444, 376, 512, 512);
    context.bezierCurveTo(580, 648, 648, 648, 716, 512);
  }

  private async writePng(path: string): Promise<string> {
    const pixelMap: image.PixelMap | undefined = await this.loadPixelMap();
    if (pixelMap === undefined) {
      return '';
    }
    let packer: image.ImagePacker | undefined = undefined;
    const temp: string = `${path}.tmp`;
    try {
      packer = await image.createImagePacker();
      const option: image.PackingOption = { format: 'image/png', quality: 100 };
      const buffer: ArrayBuffer = await packer.packToData(pixelMap, option);
      if (buffer.byteLength === 0) {
        Logger.warn('DefaultCover', 'empty png data');
        return '';
      }
      const file = fileIo.openSync(temp,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      let written: number = 0;
      try {
        written = fileIo.writeSync(file.fd, buffer);
      } finally {
        fileIo.closeSync(file);
      }
      if (written <= 0) {
        this.removeFile(temp);
        Logger.warn('DefaultCover', 'empty png write');
        return '';
      }
      if (this.fileExists(path)) {
        this.removeFile(temp);
      } else {
        try {
          fileIo.renameSync(temp, path);
        } catch (renameErr) {
          if (this.fileExists(path)) {
            this.removeFile(temp);
          } else {
            throw new Error((renameErr as BusinessError).message);
          }
        }
      }
      return path;
    } catch (err) {
      this.removeFile(temp);
      Logger.warn('DefaultCover', `write png failed: ${(err as BusinessError).message}`);
      return '';
    } finally {
      if (packer !== undefined) {
        try {
          await packer.release();
        } catch (err) {
          // 释放失败不影响已生成的图片
        }
      }
    }
  }

  private fileExists(path: string): boolean {
    try {
      return fileIo.accessSync(path);
    } catch (err) {
      return false;
    }
  }

  private removeFile(path: string): void {
    try {
      if (fileIo.accessSync(path)) {
        fileIo.unlinkSync(path);
      }
    } catch (err) {
      // 临时文件清理失败时忽略
    }
  }
}
