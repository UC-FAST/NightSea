import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { mimeFromAudioExtension } from '../../common/AudioFormats';
import { I18n } from '../../common/I18n';
import { Logger } from '../../common/Logger';
import { lyricsCopyrightSourceLabel, lyricsCopyrightText } from '../../common/LyricsCopyright';
import { Lyrics, parseLrc } from '../../model/Lyrics';
import { Song } from '../../model/Song';
import { OnlineLyricsResult, OnlineLyricsService } from '../../service/OnlineLyricsService';
import { SongSourceService } from '../../service/SongSourceService';
import { LyricsSource } from '../../service/storage/LyricsSource';
import { MusicWebAudioFile, MusicWebHost, MusicWebLibrarySnapshot } from '../../service/musicweb/MusicWebHost';
import {
  buildWebDownloadName, buildWebLyricsJson, computeLibraryRev, WebLibrarySong
} from '../../service/musicweb/MusicWebPayloads';
import { WebQuizSong } from '../../service/musicweb/MusicWebQuiz';

/** 音乐 Web 服务器宿主所需的最小读写口（由 PlayerViewModel 提供）。 */
export interface MusicServerHostContext {
  songs: () => Song[];
  songById: (id: string) => Song | undefined;
  isBlocklisted: (id: string) => boolean;
  blocklistCount: () => number;
  isFavorite: (id: string) => boolean;
  toggleFavorite: (id: string) => boolean;
  libraryVersion: () => number;
  playlistVersion: () => number;
  lyricsContent: (songId: string) => string;
  lyricsSource: (songId: string) => LyricsSource;
  coverPathFor: (song: Song) => string;
  defaultCoverPath: () => Promise<string>;
  rawFileContent: (rawPath: string) => Uint8Array | undefined;
  lowPower: () => boolean;
  /** 歌曲累计完整播放次数（本机 + 其他设备）。 */
  playCount: (songId: string) => number;
  /** 歌曲最近一次播放时间（毫秒时间戳）；无记录返回 0。 */
  lastPlayedAt: (songId: string) => number;
}

function coverKeyOf(coverPath: string): string {
  if (coverPath.length === 0) {
    return '';
  }
  const slash: number = coverPath.lastIndexOf('/');
  return slash >= 0 ? coverPath.substring(slash + 1) : coverPath;
}

/** 网页可播/可见歌曲：本地可播（非云端占位、非 NAS 在线、未屏蔽、有路径）。 */
function playableWebSong(song: Song | undefined, ctx: MusicServerHostContext): Song | undefined {
  if (song === undefined) {
    return undefined;
  }
  if (song.cloudOnly || song.remoteOnly) {
    return undefined;
  }
  if (song.filePath.length === 0 && song.sourcePath.length === 0) {
    return undefined;
  }
  if (ctx.isBlocklisted(song.id)) {
    return undefined;
  }
  return song;
}

async function openWebAudio(song: Song): Promise<MusicWebAudioFile | undefined> {
  let opened: fileIo.File | undefined = undefined;
  try {
    await SongSourceService.ensureAccess(song);
    opened = SongSourceService.openReadOnly(song);
    const file: fileIo.File = opened;
    const stat: fileIo.Stat = fileIo.statSync(file.fd);
    let closed: boolean = false;
    const sourcePath: string = song.filePath.length > 0 ? song.filePath : SongSourceService.directPath(song.sourcePath);
    const audio: MusicWebAudioFile = {
      fd: file.fd,
      size: stat.size,
      contentType: mimeFromAudioExtension(sourcePath),
      close: (): void => {
        if (closed) {
          return;
        }
        closed = true;
        try {
          fileIo.closeSync(file);
        } catch (err) { // silent-ok: 音频句柄已释放时重复关闭可忽略
        }
      }
    };
    return audio;
  } catch (error) {
    const err: BusinessError = error as BusinessError;
    Logger.warn('MusicWeb', `open audio failed: ${err.code} ${err.message}`);
    if (opened !== undefined) {
      try {
        fileIo.closeSync(opened);
      } catch (err) { // silent-ok: 打开失败后的兜底关闭失败可忽略
      }
    }
    return undefined;
  }
}

function buildWebLibrarySnapshot(ctx: MusicServerHostContext): MusicWebLibrarySnapshot {
  const songs: Song[] = ctx.songs();
  const playable: WebLibrarySong[] = [];
  for (let i = 0; i < songs.length; i++) {
    const song: Song = songs[i];
    if (playableWebSong(song, ctx) === undefined) {
      continue;
    }
    playable.push({
      id: song.id,
      title: I18n.displaySongTitle(song.title),
      artist: I18n.displayArtist(song.artist),
      album: I18n.displayAlbum(song.album),
      durationMs: Math.max(0, Math.round(song.durationMs)),
      cover: coverKeyOf(song.coverPath),
      downloadName: buildWebDownloadName(song.id, song.filePath, song.sourcePath),
      fav: ctx.isFavorite(song.id)
    });
  }
  const snapshot: MusicWebLibrarySnapshot = {
    rev: computeLibraryRev(ctx.libraryVersion(), ctx.playlistVersion(), ctx.blocklistCount(), playable.length),
    lowPower: ctx.lowPower(),
    songs: playable
  };
  return snapshot;
}

function buildWebQuizCatalog(ctx: MusicServerHostContext): WebQuizSong[] {
  const songs: Song[] = ctx.songs();
  const catalog: WebQuizSong[] = [];
  for (let i = 0; i < songs.length; i++) {
    const song: Song = songs[i];
    if (playableWebSong(song, ctx) === undefined) {
      continue;
    }
    const artist: string = song.artist.trim().length > 0 ? I18n.displayArtist(song.artist) : '';
    catalog.push({
      id: song.id,
      title: I18n.displaySongTitle(song.title),
      artist: artist,
      fav: ctx.isFavorite(song.id),
      playCount: ctx.playCount(song.id),
      lastPlayedAt: ctx.lastPlayedAt(song.id)
    });
  }
  return catalog;
}

/** 构建 HTTP 服务器使用的数据宿主：曲库/歌词/封面/音频/收藏/静态网页资源/答题目录。 */
export function buildMusicWebHost(ctx: MusicServerHostContext): MusicWebHost {
  const staticCache: Map<string, Uint8Array> = new Map<string, Uint8Array>();
  const host: MusicWebHost = {
    librarySnapshot: (): MusicWebLibrarySnapshot => buildWebLibrarySnapshot(ctx),
    lyricsJson: (songId: string): string | undefined => {
      const song: Song | undefined = playableWebSong(ctx.songById(songId), ctx);
      if (song === undefined) {
        return undefined;
      }
      const raw: string = ctx.lyricsContent(songId);
      let copyright: string = '';
      if (raw.trim().length > 0) {
        const parsed = parseLrc(raw);
        if (parsed.lines.length > 0) {
          const source: LyricsSource = ctx.lyricsSource(songId);
          copyright = lyricsCopyrightText(lyricsCopyrightSourceLabel(source.type, source.detail),
            parsed.hasTranslation);
        }
      }
      return buildWebLyricsJson(songId, raw, song.durationMs, copyright);
    },
    sourceLyricsJson: async (songId: string, source: string): Promise<string | undefined> => {
      const song: Song | undefined = playableWebSong(ctx.songById(songId), ctx);
      if (song === undefined) {
        return undefined;
      }
      // 每次请求使用独立实例：避免取消 App 主歌词检索或其他网页请求的在途请求。
      const service: OnlineLyricsService = new OnlineLyricsService();
      let result: OnlineLyricsResult = new OnlineLyricsResult('', true);
      try {
        result = await service.searchSource(source, song.title, song.artist, song.durationMs);
      } catch (error) {
        const err: BusinessError = error as BusinessError;
        Logger.warn('MusicWeb', `source lyrics failed: ${err.code} ${err.message}`);
        result = new OnlineLyricsResult('', true);
      }
      const content: string = result.content;
      let copyright: string = '';
      if (content.trim().length > 0) {
        const parsed: Lyrics = parseLrc(content);
        if (parsed.lines.length > 0) {
          copyright = lyricsCopyrightText(lyricsCopyrightSourceLabel('api', source), parsed.hasTranslation);
        }
      }
      const networkFailed: boolean = result.networkFailed && content.length === 0;
      Logger.info('MusicWeb',
        `source lyrics source=${source} song=${songId} hit=${content.length > 0} networkFailed=${networkFailed}`);
      return buildWebLyricsJson(songId, content, song.durationMs, copyright, source, networkFailed);
    },
    coverPathFor: (songId: string): string => {
      const song: Song | undefined = playableWebSong(ctx.songById(songId), ctx);
      return song === undefined ? '' : ctx.coverPathFor(song);
    },
    defaultCoverPath: (): Promise<string> => ctx.defaultCoverPath(),
    openAudio: (songId: string): Promise<MusicWebAudioFile | undefined> => {
      const song: Song | undefined = playableWebSong(ctx.songById(songId), ctx);
      if (song === undefined) {
        return Promise.resolve(undefined);
      }
      return openWebAudio(song);
    },
    songExists: (songId: string): boolean => playableWebSong(ctx.songById(songId), ctx) !== undefined,
    setFavorite: (songId: string, favorite: boolean): boolean | undefined => {
      const song: Song | undefined = playableWebSong(ctx.songById(songId), ctx);
      if (song === undefined) {
        return undefined;
      }
      if (ctx.isFavorite(songId) !== favorite) {
        ctx.toggleFavorite(songId);
      }
      return ctx.isFavorite(songId);
    },
    staticAsset: (rawPath: string): Uint8Array | undefined => {
      const cached: Uint8Array | undefined = staticCache.get(rawPath);
      if (cached !== undefined) {
        return cached;
      }
      const bytes: Uint8Array | undefined = ctx.rawFileContent(rawPath);
      if (bytes !== undefined && bytes.length > 0) {
        staticCache.set(rawPath, bytes);
      }
      return bytes;
    },
    quizCatalog: (): WebQuizSong[] => buildWebQuizCatalog(ctx)
  };
  return host;
}
