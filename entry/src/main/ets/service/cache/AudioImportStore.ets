import { util } from '@kit.ArkTS';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { media } from '@kit.MediaKit';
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
import { LoudnessTagInfo, LoudnessTagService } from '../LoudnessTagService';
import { SongSourceService } from '../SongSourceService';
import { fileExists } from '../../common/FileUtil';

const MAX_LOCAL_TEXT_BYTES: number = 4 * 1024 * 1024;

/** 从路径/URI 取去扩展名的文件名，作为无内嵌标题时的歌曲标题。 */
function titleFromUri(uri: string): string {
  const clean: string = uri.split('?')[0];
  const name: string = clean.substring(clean.lastIndexOf('/') + 1);
  let decoded: string = name;
  try {
    decoded = decodeURIComponent(name);
  } catch (err) {
    decoded = name;
  }
  const dot: number = decoded.lastIndexOf('.');
  const title: string = dot > 0 ? decoded.substring(0, dot) : decoded;
  return title.length > 0 ? title : UNKNOWN_SONG;
}

/** 音频导入：复制到沙箱、解析元数据/内嵌封面、导入同名歌词。 */
export class AudioImportStore {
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
    copyToSandbox: boolean = true): Promise<Song | undefined> {
    const song: Song | undefined =
      await this.buildSongFromPath(uri, id, folderName, sourceFolder, copyToSandbox, false, Date.now(), undefined);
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
    let file: fileIo.File | undefined = undefined;
    let extractor: media.AVMetadataExtractor | undefined = undefined;
    try {
      const candidates: string[] = [];
      if (song.filePath.length > 0) {
        candidates.push(song.filePath);
      }
      if (uri.length > 0 && uri !== song.filePath) {
        candidates.push(uri);
      }
      for (let i = 0; i < candidates.length && file === undefined; i++) {
        try {
          file = this.openSourceFile(candidates[i]);
        } catch (openErr) {
          file = undefined;
        }
      }
      if (file !== undefined) {
        const stat: fileIo.Stat = fileIo.statSync(file.fd);
        extractor = await media.createAVMetadataExtractor();
        extractor.fdSrc = { fd: file.fd, offset: 0, length: stat.size };
        const meta: media.AVMetadata = await extractor.fetchMetadata();
        if (meta.title !== undefined && meta.title.length > 0) {
          title = meta.title;
        }
        else if (wasFilenameTitle) {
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
        try {
          const pixelMap: image.PixelMap = await extractor.fetchAlbumCover();
          try {
            const saved: string = await this.saveCover(song.id, pixelMap);
            if (saved.length > 0 && saved !== coverPath) {
              coverPath = saved;
              coverChanged = true;
            }
          } finally {
            try {
              await pixelMap.release();
            } catch (releaseErr) { // silent-ok: 释放封面 PixelMap 失败不影响主流程
            }
          }
        } catch (coverErr) {
          Logger.info('Cache', 'no embedded cover on move');
        }
        extracted = true;
      }
    } catch (err) {
      Logger.warn('Cache', `reparse moved metadata failed: ${(err as BusinessError).message}`);
    } finally {
      if (extractor !== undefined) {
        try {
          await extractor.release();
        } catch (releaseErr) { // silent-ok: 释放元数据解析器失败不影响主流程
        }
      }
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (closeErr) { // silent-ok: 关闭已处理文件句柄失败不影响主流程
        }
      }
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
      Logger.warn('Cache', `import lyrics failed: ${(err as BusinessError).message}`);
      return false;
    }
  }

  /** 兼容 URI 与沙箱路径两种入参。 */
  private pathFromUri(uri: string): string {
    if (!uri.startsWith('file://')) {
      return '';
    }
    try {
      const parsed: fileUri.FileUri = new fileUri.FileUri(uri);
      return parsed.path;
    } catch (err) {
      return '';
    }
  }

  /** 用于展示的本地歌词路径：优先把 file:// URI 转成真实路径。 */
  private localLyricsPath(source: string): string {
    if (!source.startsWith('file://')) {
      return source;
    }
    const path: string = this.pathFromUri(source);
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
      const path: string = this.pathFromUri(source);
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
          Logger.warn('Cache', `close lyrics failed: ${(closeErr as BusinessError).message}`);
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
        Logger.warn('Cache', `decode utf-16le failed: ${(err as BusinessError).message}`);
      }
    }
    if (bytes.length >= 2 && bytes[0] === 0xFE && bytes[1] === 0xFF) {
      try {
        return util.TextDecoder.create('utf-16be', { ignoreBOM: true }).decodeToString(bytes);
      } catch (err) {
        Logger.warn('Cache', `decode utf-16be failed: ${(err as BusinessError).message}`);
      }
    }
    try {
      return util.TextDecoder.create('utf-8', { fatal: true, ignoreBOM: true }).decodeToString(bytes);
    } catch (utf8Err) {
      try {
        return util.TextDecoder.create('gb18030', { ignoreBOM: true }).decodeToString(bytes);
      } catch (gbErr) {
        Logger.warn('Cache', `decode lyrics failed: ${(gbErr as BusinessError).message}`);
        return '';
      }
    }
  }

  private openSourceFile(source: string): fileIo.File {
    try {
      return fileIo.openSync(source, fileIo.OpenMode.READ_ONLY);
    } catch (err) {
      const path: string = this.pathFromUri(source);
      if (path.length > 0 && path !== source) {
        try {
          return fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
        } catch (err2) {
          throw new Error((err2 as BusinessError).message);
        }
      }
      throw new Error((err as BusinessError).message);
    }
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

  private async buildSongFromPath(sourcePath: string, id: string, folderName: string,
    sourceFolder: string, copyToSandbox: boolean, overwrite: boolean,
    addedAt: number, previous: Song | undefined): Promise<Song | undefined> {
    try {
      let dest: string = sourcePath;
      if (copyToSandbox) {
        const ext: string = this.extensionOf(sourcePath);
        dest = `${this.musicDir()}/${id}.${ext}`;
        if (overwrite || !fileExists(dest)) {
          const temp: string = `${dest}.tmp`;
          if (fileExists(temp)) {
            fileIo.unlinkSync(temp);
          }
          const src = this.openSourceFile(sourcePath);
          try {
            await fileIo.copyFile(src.fd, temp);
          } finally {
            fileIo.closeSync(src);
          }
          if (fileExists(dest)) {
            fileIo.unlinkSync(dest);
          }
          await fileIo.rename(temp, dest);
        }
      } else {
        dest = SongSourceService.directPath(sourcePath);
        if (dest.length === 0) {
          return previous;
        }
      }

      const stat: fileIo.Stat | undefined = this.statSource(dest);
      if (stat === undefined) {
        return previous;
      }
      const sourceStat: fileIo.Stat = this.statSource(sourcePath) ?? stat;
      let title: string = previous !== undefined && previous.title.length > 0
        ? previous.title : titleFromUri(sourcePath);
      let artist: string = previous !== undefined && previous.artist.length > 0
        ? previous.artist : UNKNOWN_ARTIST;
      let album: string = previous !== undefined ? previous.album : '';
      let duration: number = previous !== undefined ? previous.durationMs : 0;
      let coverPath: string = previous !== undefined ? previous.coverPath : '';
      let tagCustomInfo: Record<string, string> | undefined = undefined;

      try {
        const extractor: media.AVMetadataExtractor = await media.createAVMetadataExtractor();
        try {
          const file = fileIo.openSync(dest, fileIo.OpenMode.READ_ONLY);
          try {
            extractor.fdSrc = { fd: file.fd, offset: 0, length: stat.size };
            const meta: media.AVMetadata = await extractor.fetchMetadata();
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
            try {
              const pixelMap: image.PixelMap = await extractor.fetchAlbumCover();
              try {
                coverPath = await this.saveCover(id, pixelMap);
              } finally {
                try {
                  await pixelMap.release();
                } catch (err) { // silent-ok: 释放封面 PixelMap 失败不影响主流程
                }
              }
            } catch (err) {
              Logger.info('Cache', 'no embedded cover');
            }
          } finally {
            fileIo.closeSync(file);
          }
        } finally {
          await extractor.release();
        }
      } catch (err) {
        Logger.warn('Cache', `metadata extraction skipped: ${(err as BusinessError).message}`);
      }

      const loudnessTag: LoudnessTagInfo | undefined =
        await LoudnessTagService.readTrackGain(dest, tagCustomInfo);
      if (loudnessTag !== undefined) {
        Logger.info('Loudness',
          `tag gain ${loudnessTag.gainDb}dB peak=${loudnessTag.peak} (${loudnessTag.source}) for ${title}`);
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
      song.sourcePath = sourcePath;
      song.folder = folderName;
      song.size = sourceStat.size;
      song.modifiedAt = sourceStat.mtime * MS_PER_SECOND;
      song.contentHash = previous !== undefined ? previous.contentHash : '';
      song.loudnessGainDb = loudnessTag !== undefined ? loudnessTag.gainDb : 0;
      song.loudnessPeak = loudnessTag !== undefined ? loudnessTag.peak : 0;
      song.loudnessReady = loudnessTag !== undefined;
      song.loudnessSource = loudnessTag !== undefined ? loudnessTag.source : '';
      return song;
    } catch (err) {
      Logger.error('Cache', `build song failed: ${(err as BusinessError).message}`);
      return previous;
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
}
