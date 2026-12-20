import { image } from '@kit.ImageKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { withTimeout } from '../../common/AsyncTimeout';
import { Logger } from '../../common/Logger';
import { id3TagSize, isId3Tag } from '../../common/AudioTagBytes';
import { fileExtension } from '../../common/FolderPath';
import { AudioMetadataSession } from '../audio/AudioMetadataSession';
import { AudioCoverData, AudioTagInfo } from '../audio/AudioTagModels';
import { FlacMetadataResult, parseFlacMetadata } from '../audio/FlacMetadataParsing';
import { Id3TagInfo, parseId3Tag } from '../audio/Id3TagParsing';
import {
  estimateOggDurationMs, OggMetadataResult, OggTagInfo, parseOggMetadata
} from '../audio/OggMetadataParsing';
import { estimateMp3DurationMs } from '../audio/Mp3DurationParsing';
import { NasStreamSource } from './NasStreamSource';
import { HttpRangeReader } from './HttpRangeReader';
import { nextTagProbeSize } from './RangeReadPolicy';

const METADATA_TIMEOUT_MS: number = 8000;
const COVER_TIMEOUT_MS: number = 8000;
const MAX_CONCURRENT: number = 2;
const MAX_ID3_BYTES: number = 8 * 1024 * 1024;
const TAG_PROBE_BYTES: number = 512 * 1024;
const SMB_TAG_PROBE_BYTES: number = 64 * 1024;
const MAX_TAG_BYTES: number = 8 * 1024 * 1024;
const TAG_MAX_ATTEMPTS: number = 8;
const OGG_TAIL_BYTES: number = 128 * 1024;
const ID3_HEADER_SIZE: number = 10;
const MP3_SCAN_BYTES: number = 64 * 1024;

function concatArrayBuffers(first: ArrayBuffer, second: ArrayBuffer): ArrayBuffer {
  const output: Uint8Array = new Uint8Array(first.byteLength + second.byteLength);
  output.set(new Uint8Array(first), 0);
  output.set(new Uint8Array(second), first.byteLength);
  return output.buffer;
}

/** 一条待补全的远端音频信息；size/modifiedAt 用于拒绝过期结果。 */
export class NasStreamMetadataTarget {
  songId: string = '';
  connectionId: string = '';
  remotePath: string = '';
  size: number = 0;
  modifiedAt: number = 0;
  fallbackTitle: string = '';
  fallbackArtist: string = '';
  fallbackAlbum: string = '';
}

/** 系统提取器返回的可用元数据；空字符串表示保留原值。 */
export class NasStreamMetadataResult {
  title: string = '';
  artist: string = '';
  album: string = '';
  durationMs: number = 0;
  coverPath: string = '';
}

export interface NasStreamMetadataHost {
  resolveSource: (connectionId: string, remotePath: string) =>
    Promise<NasStreamSource | undefined>;
  saveCover: (songId: string, pixelMap: image.PixelMap) => Promise<string>;
  onMetadata: (target: NasStreamMetadataTarget, result: NasStreamMetadataResult) => void;
  onFailed: (target: NasStreamMetadataTarget) => void;
}

/**
 * NAS 远端元数据与内嵌封面队列：限制并发、按可见范围懒加载、丢弃旧目录结果。
 * 网络元数据直接走 AVMetadataExtractor.setUrlSource，不下载完整音频；不进行联网封面搜索。
 */
export class NasStreamMetadataController {
  private host: NasStreamMetadataHost;
  private queue: NasStreamMetadataTarget[] = [];
  private queued: Set<string> = new Set<string>();
  private runningIds: Set<string> = new Set<string>();
  private running: number = 0;
  private generation: number = 0;

  constructor(host: NasStreamMetadataHost) {
    this.host = host;
  }

  ensure(targets: NasStreamMetadataTarget[]): void {
    for (let i = 0; i < targets.length; i++) {
      const target: NasStreamMetadataTarget = targets[i];
      if (target.songId.length === 0 || this.queued.has(target.songId) ||
        this.runningIds.has(target.songId)) {
        continue;
      }
      this.queued.add(target.songId);
      this.queue.push(target);
    }
    this.pump();
  }

  reset(): void {
    this.generation++;
    this.queue = [];
    this.queued.clear();
    this.runningIds.clear();
  }

  dispose(): void {
    this.reset();
  }

  private pump(): void {
    while (this.running < MAX_CONCURRENT && this.queue.length > 0) {
      const target: NasStreamMetadataTarget | undefined = this.queue.shift();
      if (target === undefined) {
        return;
      }
      this.queued.delete(target.songId);
      if (this.runningIds.has(target.songId)) {
        continue;
      }
      this.runningIds.add(target.songId);
      this.running++;
      const token: number = this.generation;
      this.load(target, token).finally(() => {
        if (token === this.generation) {
          this.runningIds.delete(target.songId);
        }
        this.running--;
        this.pump();
      });
    }
  }

  private releasePixelMapQuietly(pixelMap: image.PixelMap): void {
    pixelMap.release().catch((err: BusinessError) => { // silent-ok: 释放超时后迟到的封面 PixelMap 失败不影响流程
    });
  }

  private async awaitPixelMapWithTimeout(producer: Promise<image.PixelMap | undefined>, label: string):
    Promise<image.PixelMap | undefined> {
    try {
      return await withTimeout(producer, COVER_TIMEOUT_MS, label);
    } catch (error) {
      producer.then((late: image.PixelMap | undefined): void => {
        if (late !== undefined) {
          this.releasePixelMapQuietly(late);
        }
      }).catch((lateError: BusinessError) => {
        Logger.info('AudioMeta', `late cover task failed: ${lateError.message}`);
      });
      return undefined;
    }
  }

  private async load(target: NasStreamMetadataTarget, token: number): Promise<void> {
    if (token !== this.generation) {
      return;
    }
    let session: AudioMetadataSession | undefined = undefined;
    let source: NasStreamSource | undefined = undefined;
    try {
      source = await this.host.resolveSource(target.connectionId, target.remotePath);
      if (token !== this.generation) {
        return;
      }
      if (source === undefined || source.allowSelfSigned) {
        this.host.onFailed(target);
        return;
      }
      const result: NasStreamMetadataResult = new NasStreamMetadataResult();
      const directRange: boolean = source.readRange !== undefined;
      if (!directRange) {
        session = await AudioMetadataSession.openUrl(source.url, source.headers);
        if (session === undefined) {
          this.host.onFailed(target);
          return;
        }
        const meta = await session.metadata(METADATA_TIMEOUT_MS);
        if (meta !== undefined) {
          result.title = (meta.title ?? '').trim();
          result.artist = (meta.artist ?? '').trim();
          if (result.artist.length === 0) {
            result.artist = (meta.albumArtist ?? '').trim();
          }
          result.album = (meta.album ?? '').trim();
          const duration: number = Number(meta.duration ?? '');
          if (Number.isFinite(duration) && duration > 0) {
            result.durationMs = Math.round(duration);
          }
        }
        result.coverPath = await this.loadCover(session, target, token);
        if (token !== this.generation) {
          return;
        }
        const needsText: boolean = result.title.length === 0 || result.artist.length === 0 ||
          result.album.length === 0 || result.durationMs === 0;
        if (needsText || result.coverPath.length === 0) {
          await this.loadTags(source, target, result, token);
        }
      } else {
        await this.loadTags(source, target, result, token);
      }
      if (token !== this.generation) {
        return;
      }
      if (result.title.length === 0 && result.artist.length === 0 && result.album.length === 0 &&
        result.durationMs === 0 && result.coverPath.length === 0) {
        this.host.onFailed(target);
        return;
      }
      this.host.onMetadata(target, result);
    } catch (err) {
      if (token === this.generation) {
        Logger.warn('AudioMeta',
          `online metadata failed ${target.remotePath}: ${(err as BusinessError).message}`);
        this.host.onFailed(target);
      }
    } finally {
      if (session !== undefined) {
        await session.release();
      }
      if (source !== undefined && source.releaseStream !== undefined) {
        try {
          source.releaseStream();
        } catch (err) { // silent-ok: 释放在线元数据桥接源失败不影响元数据结果
        }
      }
    }
  }

  private async loadCover(session: AudioMetadataSession,
    target: NasStreamMetadataTarget, token: number): Promise<string> {
    let pixelMap: image.PixelMap | undefined = undefined;
    try {
      pixelMap = await this.awaitPixelMapWithTimeout(session.albumCover(), 'online album cover');
      if (pixelMap !== undefined && token === this.generation) {
        const saved: string = await this.host.saveCover(target.songId, pixelMap);
        if (saved.length > 0) {
          return saved;
        }
      }
    } catch (err) {
      Logger.info('AudioMeta', 'online album cover unavailable');
    } finally {
      if (pixelMap !== undefined) {
        try {
          await pixelMap.release();
        } catch (err) { // silent-ok: 释放封面 PixelMap 失败不影响元数据
        }
      }
    }
    return '';
  }

  private async loadTags(source: NasStreamSource, target: NasStreamMetadataTarget,
    result: NasStreamMetadataResult, token: number): Promise<void> {
    if (token !== this.generation) {
      return;
    }
    const extension: string = fileExtension(target.remotePath);
    if (extension === 'mp3') {
      const tagInfo: Id3TagInfo | undefined = await this.loadId3Tag(source);
      if (token !== this.generation) {
        return;
      }
      if (tagInfo !== undefined) {
        if (result.title.length === 0) {
          result.title = tagInfo.title;
        }
        if (result.artist.length === 0) {
          result.artist = tagInfo.artist;
        }
        if (result.album.length === 0) {
          result.album = tagInfo.album;
        }
        if (result.durationMs === 0) {
          result.durationMs = tagInfo.durationMs;
        }
        if (result.durationMs === 0 && tagInfo.audioStart > 0 && target.size > tagInfo.audioStart) {
          const audioEnd: number =
            Math.min(target.size - 1, tagInfo.audioStart + MP3_SCAN_BYTES);
          const audioBuffer: ArrayBuffer | undefined =
            await this.readSourceRange(source, tagInfo.audioStart, audioEnd);
          if (token !== this.generation) {
            return;
          }
          if (audioBuffer !== undefined) {
            result.durationMs = estimateMp3DurationMs(new Uint8Array(audioBuffer),
              target.size, tagInfo.audioStart);
          }
        }
        if (result.coverPath.length === 0 && tagInfo.cover !== undefined) {
          result.coverPath = await this.saveEmbeddedCover(tagInfo.cover, target, token);
        }
      }
    } else if (extension === 'flac') {
      const tagInfo: AudioTagInfo | undefined = await this.loadFlacTag(source);
      if (token !== this.generation) {
        return;
      }
      this.applyTagInfo(result, tagInfo);
      if (tagInfo !== undefined && result.coverPath.length === 0 &&
        tagInfo.cover !== undefined) {
        result.coverPath = await this.saveEmbeddedCover(tagInfo.cover, target, token);
      }
      this.logTagFallback(extension, tagInfo, result);
    } else if (extension === 'ogg' || extension === 'oga' || extension === 'opus') {
      const tagInfo: OggTagInfo | undefined = await this.loadOggTag(source);
      if (token !== this.generation) {
        return;
      }
      this.applyTagInfo(result, tagInfo);
      if (tagInfo !== undefined) {
        if (result.durationMs === 0) {
          result.durationMs = await this.loadOggDuration(source, target, tagInfo);
          if (token !== this.generation) {
            return;
          }
        }
        if (result.coverPath.length === 0 && tagInfo.cover !== undefined) {
          result.coverPath = await this.saveEmbeddedCover(tagInfo.cover, target, token);
        }
      }
      this.logTagFallback(extension, tagInfo, result);
    }
  }

  private async readSourceRange(source: NasStreamSource, start: number,
    end: number): Promise<ArrayBuffer | undefined> {
    if (source.readRange !== undefined) {
      return await source.readRange(start, end);
    }
    return await HttpRangeReader.read(source.url, source.headers, source.allowSelfSigned, start, end);
  }

  private initialTagProbeBytes(source: NasStreamSource): number {
    return source.readRange !== undefined ? SMB_TAG_PROBE_BYTES : TAG_PROBE_BYTES;
  }

  private applyTagInfo(result: NasStreamMetadataResult,
    info: AudioTagInfo | undefined): void {
    if (info === undefined) {
      return;
    }
    if (result.title.length === 0) {
      result.title = info.title;
    }
    if (result.artist.length === 0) {
      result.artist = info.artist;
    }
    if (result.album.length === 0) {
      result.album = info.album;
    }
    if (result.durationMs === 0) {
      result.durationMs = info.durationMs;
    }
  }

  /** 逐级扩大 Range，直到 FLAC metadata block 区完整或达到上限。 */
  private async loadFlacTag(source: NasStreamSource):
    Promise<AudioTagInfo | undefined> {
    const initial: number = this.initialTagProbeBytes(source);
    let prefix: ArrayBuffer | undefined = await this.readSourceRange(source, 0, initial - 1);
    if (prefix === undefined) {
      return undefined;
    }
    let info: AudioTagInfo | undefined = undefined;
    for (let attempt = 0; attempt < TAG_MAX_ATTEMPTS; attempt++) {
      const parsed: FlacMetadataResult = parseFlacMetadata(new Uint8Array(prefix));
      if (parsed.info !== undefined) {
        info = parsed.info;
      }
      if (parsed.complete) {
        return info;
      }
      const next: number = nextTagProbeSize(prefix.byteLength, parsed.requiredBytes, MAX_TAG_BYTES);
      if (next <= 0) {
        return info;
      }
      const delta: ArrayBuffer | undefined =
        await this.readSourceRange(source, prefix.byteLength, next - 1);
      if (delta === undefined) {
        return info;
      }
      prefix = concatArrayBuffers(prefix, delta);
    }
    return info;
  }

  /** 逐级扩大 Range，直到 OGG comment packet 完整或达到上限。 */
  private async loadOggTag(source: NasStreamSource): Promise<OggTagInfo | undefined> {
    const initial: number = this.initialTagProbeBytes(source);
    let prefix: ArrayBuffer | undefined = await this.readSourceRange(source, 0, initial - 1);
    if (prefix === undefined) {
      return undefined;
    }
    let info: OggTagInfo | undefined = undefined;
    for (let attempt = 0; attempt < TAG_MAX_ATTEMPTS; attempt++) {
      const parsed: OggMetadataResult = parseOggMetadata(new Uint8Array(prefix));
      if (parsed.info !== undefined) {
        info = parsed.info;
      }
      if (parsed.complete) {
        return info;
      }
      const next: number = nextTagProbeSize(prefix.byteLength, parsed.requiredBytes, MAX_TAG_BYTES);
      if (next <= 0) {
        return info;
      }
      const delta: ArrayBuffer | undefined =
        await this.readSourceRange(source, prefix.byteLength, next - 1);
      if (delta === undefined) {
        return info;
      }
      prefix = concatArrayBuffers(prefix, delta);
    }
    return info;
  }

  /** OGG 时长依赖末页 granule；尾部 Range 失败时保持 0，不影响文本/封面。 */
  private async loadOggDuration(source: NasStreamSource,
    target: NasStreamMetadataTarget, info: OggTagInfo): Promise<number> {
    if (target.size <= 0 || info.sampleRate <= 0) {
      return 0;
    }
    const start: number = Math.max(0, target.size - OGG_TAIL_BYTES);
    const end: number = target.size - 1;
    const buffer: ArrayBuffer | undefined = await this.readSourceRange(source, start, end);
    if (buffer === undefined) {
      return 0;
    }
    return estimateOggDurationMs(new Uint8Array(buffer), info.sampleRate,
      info.preSkip, info.isOpus, info.serial);
  }

  private logTagFallback(extension: string, info: AudioTagInfo | undefined,
    result: NasStreamMetadataResult): void {
    const title: number = info !== undefined && info.title.length > 0 ? 1 : 0;
    const artist: number = info !== undefined && info.artist.length > 0 ? 1 : 0;
    const album: number = info !== undefined && info.album.length > 0 ? 1 : 0;
    const cover: number = info !== undefined && info.cover !== undefined ? 1 : 0;
    Logger.info('AudioMeta', `tag fallback ext=${extension} found=${info !== undefined} ` +
      `title=${title} artist=${artist} album=${album} duration=${result.durationMs} cover=${cover}`);
  }

  /** 系统 URL 元数据失败或封面缺失时，读取 ID3v2 标签作为 MP3 兜底。 */
  private async loadId3Tag(source: NasStreamSource): Promise<Id3TagInfo | undefined> {
    const headBuffer: ArrayBuffer | undefined =
      await this.readSourceRange(source, 0, ID3_HEADER_SIZE - 1);
    if (headBuffer === undefined) {
      return undefined;
    }
    const head: Uint8Array = new Uint8Array(headBuffer);
    if (!isId3Tag(head)) {
      return undefined;
    }
    const tagSize: number = id3TagSize(head);
    if (tagSize <= 0) {
      return undefined;
    }
    const total: number = Math.min(MAX_ID3_BYTES, ID3_HEADER_SIZE + tagSize);
    if (total <= ID3_HEADER_SIZE) {
      return undefined;
    }
    const tagBuffer: ArrayBuffer | undefined =
      await this.readSourceRange(source, 0, total - 1);
    if (tagBuffer === undefined) {
      return undefined;
    }
    return parseId3Tag(new Uint8Array(tagBuffer));
  }

  private async saveEmbeddedCover(cover: AudioCoverData | undefined,
    target: NasStreamMetadataTarget, token: number): Promise<string> {
    if (cover === undefined || cover.data.length === 0 || token !== this.generation) {
      return '';
    }
    let imageSource: image.ImageSource | undefined = undefined;
    let pixelMap: image.PixelMap | undefined = undefined;
    try {
      imageSource = image.createImageSource(cover.data.buffer);
      pixelMap = await imageSource.createPixelMap();
      if (token !== this.generation) {
        return '';
      }
      return await this.host.saveCover(target.songId, pixelMap);
    } catch (err) {
      Logger.info('AudioMeta', 'embedded cover decode failed');
      return '';
    } finally {
      if (pixelMap !== undefined) {
        try {
          await pixelMap.release();
        } catch (err) { // silent-ok: 释放内嵌封面 PixelMap 失败不影响元数据
        }
      }
      if (imageSource !== undefined) {
        try {
          await imageSource.release();
        } catch (err) { // silent-ok: 释放内嵌图片源失败不影响元数据
        }
      }
    }
  }
}
