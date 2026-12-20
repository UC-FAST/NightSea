import { image } from '@kit.ImageKit';
import { Logger } from '../../common/Logger';
import { Song } from '../../model/Song';
import { NasStreamSource } from '../../service/nas/NasStreamSource';
import {
  NasStreamMetadataController, NasStreamMetadataHost, NasStreamMetadataResult,
  NasStreamMetadataTarget
} from '../../service/nas/NasStreamMetadataController';

/** 目标端接续恢复在线歌曲补拉取元数据所需的宿主接口。 */
export interface ContinuationMetadataHost {
  resolveSource: (connectionId: string, remotePath: string) => Promise<NasStreamSource | undefined>;
  saveCover: (songId: string, pixelMap: image.PixelMap) => Promise<string>;
  currentNasSong: () => Song | undefined;
  onMetadataApplied: (song: Song) => void;
}

/** 由接续恢复的在线歌曲构造元数据补全目标。 */
export function buildContinuationMetadataTarget(song: Song): NasStreamMetadataTarget {
  const target: NasStreamMetadataTarget = new NasStreamMetadataTarget();
  target.songId = song.id;
  target.connectionId = song.remoteConnectionId;
  target.remotePath = song.sourcePath;
  target.size = song.size;
  target.modifiedAt = 0;
  target.fallbackTitle = song.title;
  target.fallbackArtist = song.artist;
  target.fallbackAlbum = song.album;
  return target;
}

/** 只覆盖非空/有效的远端元数据字段；空结果保留接续快照原值。返回是否有字段发生变化。 */
export function applyContinuationMetadataResult(song: Song,
  result: NasStreamMetadataResult): boolean {
  let changed: boolean = false;
  if (result.title.length > 0 && song.title !== result.title) {
    song.title = result.title;
    changed = true;
  }
  if (result.artist.length > 0 && song.artist !== result.artist) {
    song.artist = result.artist;
    changed = true;
  }
  if (result.album.length > 0 && song.album !== result.album) {
    song.album = result.album;
    changed = true;
  }
  if (Number.isFinite(result.durationMs) && result.durationMs > 0 &&
    song.durationMs !== result.durationMs) {
    song.durationMs = result.durationMs;
    changed = true;
  }
  if (result.coverPath.length > 0 && song.coverPath !== result.coverPath) {
    song.coverPath = result.coverPath;
    changed = true;
  }
  return changed;
}

/** 复制在线 Song 全部字段，用于以引用替换触发 V2 UI 刷新。 */
export function cloneNasSong(song: Song): Song {
  const copy: Song = new Song();
  copy.id = song.id;
  copy.title = song.title;
  copy.artist = song.artist;
  copy.album = song.album;
  copy.durationMs = song.durationMs;
  copy.filePath = song.filePath;
  copy.coverPath = song.coverPath;
  copy.addedAt = song.addedAt;
  copy.sourceFolder = song.sourceFolder;
  copy.sourcePath = song.sourcePath;
  copy.folder = song.folder;
  copy.size = song.size;
  copy.modifiedAt = song.modifiedAt;
  copy.contentHash = song.contentHash;
  copy.loudnessGainDb = song.loudnessGainDb;
  copy.loudnessPeak = song.loudnessPeak;
  copy.loudnessReady = song.loudnessReady;
  copy.loudnessSource = song.loudnessSource;
  copy.cloudOnly = song.cloudOnly;
  copy.cloudPath = song.cloudPath;
  copy.trackNo = song.trackNo;
  copy.remoteOnly = song.remoteOnly;
  copy.remoteConnectionId = song.remoteConnectionId;
  return copy;
}

/** 回调结果只允许应用到本次请求且仍是当前在线播放的歌曲。 */
export function canApplyContinuationMetadata(activeSongId: string, targetSongId: string,
  currentSongId: string): boolean {
  return activeSongId.length > 0 && targetSongId === activeSongId && currentSongId === targetSongId;
}

/**
 * 接续恢复后的在线元数据/内嵌封面补拉取：复用 NasStreamMetadataController 管线，
 * 不阻塞起播；失败静默保留快照信息与默认封面，过期结果直接丢弃。
 */
export class ContinuationMetadataController {
  private host: ContinuationMetadataHost;
  private fetcher: NasStreamMetadataController;
  private activeSongId: string = '';

  constructor(host: ContinuationMetadataHost) {
    this.host = host;
    const metadataHost: NasStreamMetadataHost = {
      resolveSource: (connectionId: string, remotePath: string): Promise<NasStreamSource | undefined> =>
        this.host.resolveSource(connectionId, remotePath),
      saveCover: (songId: string, pixelMap: image.PixelMap): Promise<string> =>
        this.host.saveCover(songId, pixelMap),
      onMetadata: (target: NasStreamMetadataTarget, result: NasStreamMetadataResult): void => {
        this.handleMetadata(target, result);
      },
      onFailed: (target: NasStreamMetadataTarget): void => {
        Logger.info('Continue', `nas continuation metadata unavailable: ${target.remotePath}`);
      }
    };
    this.fetcher = new NasStreamMetadataController(metadataHost);
  }

  /** 接续恢复起播后请求补拉取；不等待结果。 */
  request(song: Song): void {
    if (!song.remoteOnly || song.remoteConnectionId.length === 0 || song.sourcePath.length === 0) {
      return;
    }
    this.fetcher.reset();
    this.activeSongId = song.id;
    const targets: NasStreamMetadataTarget[] = [buildContinuationMetadataTarget(song)];
    this.fetcher.ensure(targets);
  }

  cancel(): void {
    this.activeSongId = '';
    this.fetcher.reset();
  }

  private handleMetadata(target: NasStreamMetadataTarget, result: NasStreamMetadataResult): void {
    const current: Song | undefined = this.host.currentNasSong();
    const currentId: string = current !== undefined ? current.id : '';
    if (current === undefined ||
      !canApplyContinuationMetadata(this.activeSongId, target.songId, currentId)) {
      return;
    }
    if (!applyContinuationMetadataResult(current, result)) {
      return;
    }
    this.host.onMetadataApplied(current);
  }
}
