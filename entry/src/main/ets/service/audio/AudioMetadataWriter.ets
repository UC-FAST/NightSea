import { avSession } from '@kit.AVSessionKit';
import { image } from '@kit.ImageKit';
import { fileUri } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { I18n } from '../../common/I18n';
import { Song } from '../../model/Song';
import { CacheService } from '../CacheService';

const ARTWORK_FALLBACK_MS: number = 1500;

/** 播控中心元数据/封面写入与歌词同步。 */
export class AudioMetadataWriter {
  private getSession: () => avSession.AVSession | undefined;
  private getSong: () => Song | undefined;
  private getDuration: () => number;
  private onFormCard: (force: boolean) => void;

  private metadata: avSession.AVMetadata | undefined = undefined;
  private emptyArtwork: image.PixelMap | undefined = undefined;
  private lastArtwork: image.PixelMap | undefined = undefined;
  private lastArtworkPath: string = '';
  private metadataToken: number = 0;
  private artworkFallbackTimer: number = -1;
  private lastLyric: string = '';
  private lastSingleLyric: string = '';

  constructor(getSession: () => avSession.AVSession | undefined,
    getSong: () => Song | undefined,
    getDuration: () => number,
    onFormCard: (force: boolean) => void) {
    this.getSession = getSession;
    this.getSong = getSong;
    this.getDuration = getDuration;
    this.onFormCard = onFormCard;
  }

  resetForLoad(): void {
    this.lastLyric = '';
    this.lastSingleLyric = '';
    this.metadata = undefined;
  }

  clearForDisplaySong(): void {
    this.lastLyric = '';
    this.lastSingleLyric = '';
    this.lastArtwork = undefined;
    this.lastArtworkPath = '';
    this.metadata = undefined;
  }

  destroy(): void {
    this.metadataToken++;
    this.clearArtworkFallback();
    this.lastArtwork = undefined;
    this.lastArtworkPath = '';
  }

  getLyricText(): string {
    return this.lastLyric;
  }

  getCurrentArtwork(): image.PixelMap | undefined {
    return this.lastArtwork !== undefined ? this.lastArtwork : this.emptyArtwork;
  }

  /** 按当前歌曲解析封面，避免投播 item 复用上一首的 lastArtwork。 */
  async getArtworkForSong(song: Song): Promise<image.PixelMap | undefined> {
    if (song.coverPath.length === 0 || !CacheService.getInstance().data.songs.hasFile(song.coverPath)) {
      await this.prepareEmptyArtwork();
      return this.emptyArtwork;
    }
    if (song.coverPath === this.lastArtworkPath && this.lastArtwork !== undefined) {
      return this.lastArtwork;
    }
    const pixelMap: image.PixelMap | undefined =
      await CacheService.getInstance().data.cover.loadCover(song.coverPath);
    if (pixelMap !== undefined) {
      return pixelMap;
    }
    await this.prepareEmptyArtwork();
    return this.emptyArtwork;
  }

  /** 投播 item 的封面 URI；本地文件转 file://，远端能否读取由投播服务决定。 */
  getAlbumCoverUri(song: Song): string {
    if (song.coverPath.length === 0 || !CacheService.getInstance().data.songs.hasFile(song.coverPath)) {
      return '';
    }
    if (song.coverPath.startsWith('file://') || song.coverPath.startsWith('content://')) {
      return song.coverPath;
    }
    try {
      return fileUri.getUriFromPath(song.coverPath);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Cast', `cover uri failed: ${err.message}`);
      return '';
    }
  }

  setLyrics(lyric: string, singleLine: string): void {
    this.lastLyric = lyric;
    this.lastSingleLyric = singleLine;
    this.pushLyricMetadata();
  }

  updateLyricLine(singleLine: string): void {
    if (singleLine === this.lastSingleLyric) {
      return;
    }
    this.lastSingleLyric = singleLine;
    this.pushLyricMetadata();
  }

  async prepareEmptyArtwork(): Promise<void> {
    if (this.emptyArtwork !== undefined) {
      return;
    }
    const generated: image.PixelMap | undefined =
      await CacheService.getInstance().data.cover.loadDefaultArtwork();
    if (generated !== undefined) {
      this.emptyArtwork = generated;
      return;
    }
    const side: number = 256;
    const buffer: ArrayBuffer = new ArrayBuffer(side * side * 4);
    const pixels: Uint8Array = new Uint8Array(buffer);
    for (let i = 0; i < pixels.length; i += 4) {
      pixels[i] = 28;
      pixels[i + 1] = 28;
      pixels[i + 2] = 30;
      pixels[i + 3] = 255;
    }
    const imageSize: image.Size = { width: side, height: side };
    const options: image.InitializationOptions = {
      size: imageSize,
      pixelFormat: image.PixelMapFormat.RGBA_8888,
      editable: false,
      alphaType: image.AlphaType.UNPREMUL
    };
    try {
      this.emptyArtwork = await image.createPixelMap(buffer, options);
    } catch (err) {
      Logger.warn('Audio', `empty artwork fallback failed: ${(err as BusinessError).message}`);
    }
  }

  updateMetadata(): void {
    this.onFormCard(false);
    const session: avSession.AVSession | undefined = this.getSession();
    const song: Song | undefined = this.getSong();
    if (session === undefined || song === undefined) {
      return;
    }
    const token: number = ++this.metadataToken;
    this.clearArtworkFallback();
    const songId: string = song.id;

    if (song.coverPath.length === 0) {
      if (CacheService.getInstance().data.cover.isCoverMissed(songId)) {
        this.lastArtwork = this.emptyArtwork;
        this.lastArtworkPath = '';
        this.writeMetadata(song, this.emptyArtwork, 'default');
        return;
      }
      this.writeMetadata(song, this.lastArtwork ?? this.emptyArtwork,
        this.lastArtwork !== undefined ? 'previous' : 'default');
      this.scheduleArtworkFallback(songId, token);
      return;
    }

    if (song.coverPath === this.lastArtworkPath && this.lastArtwork !== undefined) {
      this.writeMetadata(song, this.lastArtwork, 'reuse');
      this.onFormCard(true);
      return;
    }

    const startedAt: number = Date.now();
    CacheService.getInstance().data.cover.loadCover(song.coverPath).then((pixelMap: image.PixelMap | undefined) => {
      if (token !== this.metadataToken) {
        return;
      }
      const current: Song | undefined = this.getSong();
      if (current === undefined || current.id !== songId) {
        return;
      }
      if (pixelMap === undefined) {
        this.writeMetadata(current, this.lastArtwork ?? this.emptyArtwork,
          this.lastArtwork !== undefined ? 'previous' : 'default');
        this.scheduleArtworkFallback(songId, token);
        return;
      }
      Logger.info('Audio', `artwork ready id=${songId} cost=${Date.now() - startedAt}ms`);
      this.lastArtwork = pixelMap;
      this.lastArtworkPath = current.coverPath;
      this.writeMetadata(current, pixelMap, 'cover');
      this.onFormCard(true);
    });
  }

  private writeMetadata(song: Song, artwork: image.PixelMap | undefined, source: string): void {
    const session: avSession.AVSession | undefined = this.getSession();
    if (session === undefined) {
      return;
    }
    const metadata: avSession.AVMetadata = {
      assetId: song.id,
      title: I18n.displaySongTitle(song.title),
      artist: I18n.displayArtist(song.artist),
      album: I18n.displayAlbum(song.album),
      duration: this.getDuration(),
      lyric: this.lastLyric,
      singleLyricText: this.lastSingleLyric,
      filter: avSession.ProtocolType.TYPE_CAST_PLUS_STREAM | avSession.ProtocolType.TYPE_DLNA
    };
    if (artwork !== undefined) {
      metadata.mediaImage = artwork;
    }
    this.metadata = metadata;
    Logger.info('Audio', `metadata write id=${song.id} artwork=${source}`);
    session.setAVMetadata(metadata)
      .catch((err: BusinessError) => Logger.warn('Audio', `metadata failed: ${err.message}`));
  }

  private pushLyricMetadata(): void {
    const session: avSession.AVSession | undefined = this.getSession();
    const metadata: avSession.AVMetadata | undefined = this.metadata;
    const song: Song | undefined = this.getSong();
    if (session === undefined || metadata === undefined || song === undefined ||
      metadata.assetId !== song.id) {
      return;
    }
    metadata.lyric = this.lastLyric;
    metadata.singleLyricText = this.lastSingleLyric;
    session.setAVMetadata(metadata)
      .catch((err: BusinessError) => Logger.warn('Audio', `lyric metadata failed: ${err.message}`));
  }

  private clearArtworkFallback(): void {
    if (this.artworkFallbackTimer >= 0) {
      clearTimeout(this.artworkFallbackTimer);
      this.artworkFallbackTimer = -1;
    }
  }

  private scheduleArtworkFallback(songId: string, token: number): void {
    this.clearArtworkFallback();
    this.artworkFallbackTimer = setTimeout(() => {
      this.artworkFallbackTimer = -1;
      if (token !== this.metadataToken) {
        return;
      }
      const current: Song | undefined = this.getSong();
      if (current === undefined || current.id !== songId) {
        return;
      }
      if (current.coverPath.length > 0 && CacheService.getInstance().data.songs.hasFile(current.coverPath)) {
        return;
      }
      this.lastArtwork = this.emptyArtwork;
      this.lastArtworkPath = '';
      this.writeMetadata(current, this.emptyArtwork, 'default-timeout');
      this.onFormCard(true);
    }, ARTWORK_FALLBACK_MS);
  }
}
