import { util } from '@kit.ArkTS';
import { fileIo } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import {
  UNKNOWN_ARTIST,
  UNKNOWN_SONG,
  ROOT_FOLDER_NAME,
  MS_PER_SECOND
} from '../../common/Constants';
import { Song } from '../../model/Song';
import { writeLrcOffset } from '../../model/Lyrics';
import { AudioTagService } from '../AudioTagService';
import { LocalLoudnessResult, resolveLocalLoudness } from '../audio/LocalLoudnessResolver';
import { SongSourceService } from '../SongSourceService';
import { AudioMetadataSession } from '../audio/AudioMetadataSession';
import { openReadOnly } from '../../common/FileUtil';
import { fileExtensionOr, fileStem } from '../../common/FolderPath';
import { localPathOrEmpty } from '../../common/PathKey';

const MAX_LOCAL_TEXT_BYTES: number = 4 * 1024 * 1024;

/** 从路径/URI 取去扩展名的文件名，作为无内嵌标题时的歌曲标题。 */
function titleFromUri(uri: string): string {
  const title: string = fileStem(uri);
  return title.length > 0 ? title : UNKNOWN_SONG;
}

/** 音频导入：复制到沙箱、解析元数据/内嵌封面、导入同名歌词。 */
export class AudioImporter {
  private musicDir: () => string;
  private saveCover: (id: string, pixelMap: image.PixelMap) => Promise<string>;
  private saveLyrics: (id: string, content: string, sourceType: string, sourceDetail: string) => boolean;

  constructor(musicDir: () => string,
    saveCover: (id: string, pixelMap: image.PixelMap) => Promise<string>,
    saveLyrics: (id: string, content: string, sourceType: string, sourceDetail: string) => boolean) {
    this.musicDir = musicDir;
    this.saveCover = saveCover;
    this.saveLyrics = saveLyrics;
  }

  async importAudio(uri: string, id: string, copyToSandbox: boolean = true): Promise<Song | undefined> {
    return this.buildSongFromPath(uri, id, ROOT_FOLDER_NAME, this.musicDir(), copyToSandbox, false, Date.now(), undefined);
  }

  /** 从用户选择的音乐文件夹导入，保留来源文件夹与相对分类名。 */
  async importAudioFromFolder(uri: string, id: string, folderName: string,
    sourceFolder: string, sourceSize: number = 0, sourceModifiedAt: number = 0,
    copyToSandbox: boolean = true, logicalSourcePath: string = '',
    preferredTitle: string = ''): Promise<Song | undefined> {
    const song: Song | undefined =
      await this.buildSongFromPath(uri, id, folderName, sourceFolder, copyToSandbox, false, Date.now(),
        undefined, logicalSourcePath, preferredTitle);
    if (song !== undefined) {
      song.size = sourceSize > 0 ? sourceSize : song.size;
      song.modifiedAt = sourceModifiedAt > 0 ? sourceModifiedAt : song.modifiedAt;
    }
    return song;
  }

  /** 同路径文件内容变化时，用原 id 重新复制/重解析元数据。 */
  async refreshAudioFromFolder(uri: string, existing: Song, folderName: string,
    sourceFolder: string, sourceSize: number, sourceModifiedAt: number,
    copyToSandbox: boolean = true): Promise<Song | undefined> {
    const previous: Song = existing;
    const song: Song | undefined = await this.buildSongFromPath(uri, previous.id, folderName, sourceFolder,
      copyToSandbox, true, previous.addedAt, previous);
    if (song === undefined || song === previous) {
      return undefined;
    }
    song.size = sourceSize > 0 ? sourceSize : song.size;
    song.modifiedAt = sourceModifiedAt > 0 ? sourceModifiedAt : song.modifiedAt;
    return song;
  }

  /**
   * 改名/移动后按新路径重解析元数据并写回歌曲。
   * 内嵌标题优先；无内嵌标题且原标题来自旧文件名时改用新文件名。
   * 返回封面是否变化，供调用方刷新 coverVersion。
   */
  async refreshMovedMetadata(uri: string, song: Song, previousSourcePath: string): Promise<boolean> {
    const filenameTitle: string = titleFromUri(uri);
    const wasFilenameTitle: boolean = song.title.length === 0 ||
      song.title === titleFromUri(previousSourcePath);
    let title: string = song.title;
    let artist: string = song.artist;
    let album: string = song.album;
    let duration: number = song.durationMs;
    let coverPath: string = song.coverPath;
    let coverChanged: boolean = false;
    let extracted: boolean = false;
    try {
      const candidates: string[] = [];
      if (song.filePath.length > 0) {
        candidates.push(song.filePath);
      }
      if (uri.length > 0 && uri !== song.filePath) {
        candidates.push(uri);
      }
      const session: AudioMetadataSession | undefined =
        await AudioMetadataSession.openFirst(candidates);
      if (session !== undefined) {
        try {
          const meta = await session.metadata();
          if (meta !== undefined) {
            if (meta.title !== undefined && meta.title.length > 0) {
              title = meta.title;
            } else if (wasFilenameTitle) {
              title = filenameTitle;
            }
            if (meta.artist !== undefined && meta.artist.length > 0) {
              artist = meta.artist;
            }
            if (meta.album !== undefined) {
              album = meta.album;
            }
            if (meta.duration !== undefined) {
              const parsed: number = Number(meta.duration);
              if (!Number.isNaN(parsed)) {
                duration = parsed;
              }
            }
            const pixelMap: image.PixelMap | undefined = await session.albumCover();
            if (pixelMap !== undefined) {
              try {
                const saved: string = await this.saveCover(song.id, pixelMap);
                if (saved.length > 0 && saved !== coverPath) {
                  coverPath = saved;
                  coverChanged = true;
                }
              } finally {
                await AudioMetadataSession.releaseCover(pixelMap);
              }
            }
            extracted = true;
          }
        } finally {
          await session.release();
        }
      }
    } catch (err) {
      Logger.warn('Storage', `reparse moved metadata failed: ${(err as BusinessError).message}`);
    }
    if (!extracted && wasFilenameTitle) {
      title = filenameTitle;
    }
    song.title = title;
    song.artist = artist;
    song.album = album;
    song.durationMs = duration;
    song.coverPath = coverPath;
    return coverChanged;
  }

  /** 导入同名 .lrc 歌词到缓存目录，覆盖已有内容，并记录来源路径。 */
  importLyricsFromUri(uri: string, id: string, preserveOffsetMs: number = -1): boolean {
    try {
      let content: string = this.readTextFromSource(uri);
      if (content.length === 0) {
        return false;
      }
      // 文件夹重复同步同一侧车歌词时，保留应用内调整过的偏移。
      if (preserveOffsetMs >= 0) {
        content = writeLrcOffset(content, preserveOffsetMs);
      }
      const sourcePath: string = this.localLyricsPath(uri);
      const saved: boolean = this.saveLyrics(id, content, 'local', sourcePath);
      if (saved) {
        Logger.info('Lyrics', `local lrc imported: ${sourcePath}`);
      }
      return saved;
    } catch (err) {
      Logger.warn('Storage', `import lyrics failed: ${(err as BusinessError).message}`);
      return false;
    }
  }

  /** 用于展示的本地歌词路径：优先把 file:// URI 转成真实路径。 */
  private localLyricsPath(source: string): string {
    if (!source.startsWith('file://')) {
      return source;
    }
    const path: string = localPathOrEmpty(source);
    return path.length > 0 ? path : source;
  }

  private readTextFromSource(source: string): string {
    let file: fileIo.File | undefined = undefined;
    try {
      file = fileIo.openSync(source, fileIo.OpenMode.READ_ONLY);
      const stat: fileIo.Stat = fileIo.statSync(file.fd);
      const size: number = Math.min(stat.size, MAX_LOCAL_TEXT_BYTES);
      if (size <= 0) {
        return '';
      }
      const buffer: ArrayBuffer = new ArrayBuffer(size);
      const readLen: number = fileIo.readSync(file.fd, buffer);
      if (readLen <= 0) {
        return '';
      }
      return this.decodeLyricsText(new Uint8Array(buffer, 0, readLen));
    } catch (err) {
      const path: string = localPathOrEmpty(source);
      if (path.length > 0 && path !== source) {
        try {
          return fileIo.readTextSync(path);
        } catch (fallbackErr) {
          throw new Error((fallbackErr as BusinessError).message);
        }
      }
      throw new Error((err as BusinessError).message);
    } finally {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (closeErr) {
          Logger.warn('Storage', `close lyrics failed: ${(closeErr as BusinessError).message}`);
        }
      }
    }
  }

  /** 按 BOM 选择 UTF-8/UTF-16；无 BOM 时 UTF-8 优先，中文 GBK/GB18030 兜底。 */
  private decodeLyricsText(bytes: Uint8Array): string {
    if (bytes.length >= 2 && bytes[0] === 0xFF && bytes[1] === 0xFE) {
      try {
        return util.TextDecoder.create('utf-16le', { ignoreBOM: true }).decodeToString(bytes);
      } catch (err) {
        Logger.warn('Storage', `decode utf-16le failed: ${(err as BusinessError).message}`);
      }
    }
    if (bytes.length >= 2 && bytes[0] === 0xFE && bytes[1] === 0xFF) {
      try {
        return util.TextDecoder.create('utf-16be', { ignoreBOM: true }).decodeToString(bytes);
      } catch (err) {
        Logger.warn('Storage', `decode utf-16be failed: ${(err as BusinessError).message}`);
      }
    }
    try {
      return util.TextDecoder.create('utf-8', { fatal: true, ignoreBOM: true }).decodeToString(bytes);
    } catch (utf8Err) {
      try {
        return util.TextDecoder.create('gb18030', { ignoreBOM: true }).decodeToString(bytes);
      } catch (gbErr) {
        Logger.warn('Storage', `decode lyrics failed: ${(gbErr as BusinessError).message}`);
        return '';
      }
    }
  }

  private openSourceFile(source: string): fileIo.File {
    return openReadOnly(source);
  }

  /** 通过打开的 fd 读取源文件状态，兼容 Picker URI 无法直接 stat 的情况。 */
  private statSource(source: string): fileIo.Stat | undefined {
    let file: fileIo.File | undefined = undefined;
    try {
      file = this.openSourceFile(source);
      return fileIo.statSync(file.fd);
    } catch (err) {
      return undefined;
    } finally {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (closeErr) { // silent-ok: 关闭状态探测句柄失败不影响结果
        }
      }
    }
  }

  /** 异步读取路径状态，避免逐首导入时在主线程 openSync/statSync；URI 不支持时回退 fd 探测。 */
  private async statPathAsync(path: string): Promise<fileIo.Stat | undefined> {
    if (path.length === 0) {
      return undefined;
    }
    try {
      return await fileIo.stat(path);
    } catch (err) {
      return this.statSource(path);
    }
  }

  private async pathExistsAsync(path: string): Promise<boolean> {
    if (path.length === 0) {
      return false;
    }
    try {
      return await fileIo.access(path);
    } catch (err) {
      return false;
    }
  }

  private async buildSongFromPath(sourcePath: string, id: string, folderName: string,
    sourceFolder: string, copyToSandbox: boolean, overwrite: boolean,
    addedAt: number, previous: Song | undefined, logicalSourcePath: string = '',
    preferredTitle: string = ''): Promise<Song | undefined> {
    try {
      let dest: string = sourcePath;
      let sourceStat: fileIo.Stat | undefined = undefined;
      if (copyToSandbox) {
        const ext: string = fileExtensionOr(sourcePath, 'mp3');
        dest = `${this.musicDir()}/${id}.${ext}`;
        if (overwrite || !(await this.pathExistsAsync(dest))) {
          const temp: string = `${dest}.tmp`;
          if (await this.pathExistsAsync(temp)) {
            await fileIo.unlink(temp);
          }
          const src = this.openSourceFile(sourcePath);
          try {
            sourceStat = await fileIo.stat(src.fd);
            await fileIo.copyFile(src.fd, temp);
          } finally {
            await fileIo.close(src);
          }
          if (await this.pathExistsAsync(dest)) {
            await fileIo.unlink(dest);
          }
          await fileIo.rename(temp, dest);
        }
      } else {
        dest = SongSourceService.directPath(sourcePath);
        if (dest.length === 0) {
          return previous;
        }
      }

      const stat: fileIo.Stat | undefined = await this.statPathAsync(dest);
      if (stat === undefined) {
        return previous;
      }
      if (sourceStat === undefined) {
        sourceStat = dest === sourcePath ? stat : await this.statPathAsync(sourcePath);
      }
      if (sourceStat === undefined) {
        sourceStat = stat;
      }
      let title: string = previous !== undefined && previous.title.length > 0
        ? previous.title
        : (preferredTitle.length > 0 ? preferredTitle : titleFromUri(sourcePath));
      let artist: string = previous !== undefined && previous.artist.length > 0
        ? previous.artist : UNKNOWN_ARTIST;
      let album: string = previous !== undefined ? previous.album : '';
      let duration: number = previous !== undefined ? previous.durationMs : 0;
      let coverPath: string = previous !== undefined ? previous.coverPath : '';
      let tagCustomInfo: Record<string, string> | undefined = undefined;

      try {
        const session: AudioMetadataSession | undefined = await AudioMetadataSession.open(dest);
        if (session !== undefined) {
          try {
            const meta = await session.metadata();
            if (meta !== undefined) {
              tagCustomInfo = meta.customInfo;
              if (meta.title !== undefined && meta.title.length > 0) {
                title = meta.title;
              }
              if (meta.artist !== undefined && meta.artist.length > 0) {
                artist = meta.artist;
              }
              if (meta.album !== undefined) {
                album = meta.album;
              }
              if (meta.duration !== undefined) {
                const parsed: number = Number(meta.duration);
                if (!Number.isNaN(parsed)) {
                  duration = parsed;
                }
              }
              const pixelMap: image.PixelMap | undefined = await session.albumCover();
              if (pixelMap !== undefined) {
                try {
                  coverPath = await this.saveCover(id, pixelMap);
                } finally {
                  await AudioMetadataSession.releaseCover(pixelMap);
                }
              }
            }
          } finally {
            await session.release();
          }
        }
      } catch (err) {
        Logger.warn('Storage', `metadata extraction skipped: ${(err as BusinessError).message}`);
      }

      const loudness: LocalLoudnessResult | undefined =
        await resolveLocalLoudness(dest, tagCustomInfo);
      const loudnessGainDb: number = loudness !== undefined ? loudness.gainDb : 0;
      const loudnessPeak: number = loudness !== undefined ? loudness.peak : 0;
      const loudnessReady: boolean = loudness !== undefined;
      const loudnessSource: string = loudness !== undefined ? loudness.source : '';

      // 普通导入保持懒解析（打开专辑时回填）；同路径内容刷新时重新读取，避免沿用旧音轨号。
      let trackNo: number = previous !== undefined ? previous.trackNo : 0;
      if (overwrite) {
        trackNo = await AudioTagService.readTrackNumber(dest, tagCustomInfo);
      }

      const song = new Song();
      song.id = id;
      song.title = title;
      song.artist = artist;
      song.album = album;
      song.durationMs = duration;
      song.filePath = dest;
      song.coverPath = coverPath;
      song.addedAt = addedAt;
      song.sourceFolder = sourceFolder;
      song.sourcePath = logicalSourcePath.length > 0 ? logicalSourcePath : sourcePath;
      song.folder = folderName;
      song.size = sourceStat.size;
      song.modifiedAt = sourceStat.mtime * MS_PER_SECOND;
      song.contentHash = previous !== undefined ? previous.contentHash : '';
      song.loudnessGainDb = loudnessGainDb;
      song.loudnessPeak = loudnessPeak;
      song.loudnessReady = loudnessReady;
      song.loudnessSource = loudnessSource;
      song.trackNo = trackNo;
      return song;
    } catch (err) {
      Logger.error('Storage', `build song failed: ${(err as BusinessError).message}`);
      return previous;
    }
  }
}
