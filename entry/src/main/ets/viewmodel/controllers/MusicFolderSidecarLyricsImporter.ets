import { common } from '@kit.AbilityKit';
import { Song } from '../../model/Song';
import { readLrcOffset } from '../../model/Lyrics';
import { shouldReplaceLyrics } from '../../common/MusicFolderSyncGuard';
import { LyricsCacheAccess } from '../../service/storage/LyricsCacheAccess';
import { AudioImportAccess } from '../../service/storage/AudioImportAccess';
import { LyricsSource } from '../../service/storage/LyricsSource';
import { MusicFolderService } from '../../service/MusicFolderService';
import { cloudLyricsSyncService } from '../../service/CloudLyricsSyncService';

/** 侧车歌词导入所需的宿主能力（MusicFolderSyncHost 继承此接口）。 */
export interface MusicFolderSidecarLyricsHost {
  getContext: () => common.UIAbilityContext | undefined;
  getSongs: () => Song[];
  indexOfId: (id: string) => number;
}

/** 文件夹同步时导入音频旁的同名 .lrc，并异步补写云端歌词行。 */
export class MusicFolderSidecarLyricsImporter {
  private lyrics: LyricsCacheAccess;
  private imports: AudioImportAccess;
  private host: MusicFolderSidecarLyricsHost;

  constructor(lyrics: LyricsCacheAccess, imports: AudioImportAccess, host: MusicFolderSidecarLyricsHost) {
    this.lyrics = lyrics;
    this.imports = imports;
    this.host = host;
  }

  /** 已有/移动歌曲：有侧车文件且来源优先级允许覆盖时导入；返回是否写入。 */
  importIfPreferred(lrcUri: string, songId: string): boolean {
    return lrcUri.length > 0 && this.shouldImportSidecarLyrics(songId, lrcUri) &&
      this.importSidecarLyrics(lrcUri, songId);
  }

  /** 新导入歌曲：有侧车文件即导入；返回是否写入。 */
  importForNewSong(lrcUri: string, songId: string): boolean {
    return lrcUri.length > 0 && this.importSidecarLyrics(lrcUri, songId);
  }

  /** 重导侧车歌词时保留应用内偏移；新歌沿用文件自带 offset。 */
  private importSidecarLyrics(lrcUri: string, songId: string): boolean {
    const preserveOffsetMs: number = this.lyrics.hasLyrics(songId)
      ? readLrcOffset(this.lyrics.loadLyrics(songId)) : -1;
    const saved: boolean = this.imports.importLyricsFromUri(lrcUri, songId, preserveOffsetMs);
    if (saved) {
      this.pushLyricsToCloud(songId);
    }
    return saved;
  }

  /** 文件夹同步导入歌词后异步补写云端行；失败不影响本地导入。 */
  private pushLyricsToCloud(songId: string): void {
    const context = this.host.getContext();
    const index: number = this.host.indexOfId(songId);
    if (context === undefined || index < 0) {
      return;
    }
    const content: string = this.lyrics.loadLyrics(songId);
    if (content.length === 0) {
      return;
    }
    const source: LyricsSource = this.lyrics.getLyricsSource(songId);
    cloudLyricsSyncService.saveDetached(context, this.host.getSongs()[index], content,
      source.type, source.detail);
  }

  /** 手动歌词/在线歌词优先；只有没有歌词或来源就是同一个 .lrc 时才允许侧车歌词覆盖。 */
  private shouldImportSidecarLyrics(songId: string, lrcUri: string): boolean {
    const hasLyrics: boolean = this.lyrics.hasLyrics(songId);
    if (!hasLyrics) {
      return true;
    }
    const source: LyricsSource = this.lyrics.getLyricsSource(songId);
    const oldKey: string = MusicFolderService.dedupKey(source.detail).toLowerCase();
    const newKey: string = MusicFolderService.dedupKey(lrcUri).toLowerCase();
    return shouldReplaceLyrics(hasLyrics, source.type, oldKey, newKey);
  }
}
