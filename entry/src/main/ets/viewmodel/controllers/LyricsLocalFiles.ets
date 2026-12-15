import { common } from '@kit.AbilityKit';
import { picker } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { I18n } from '../../common/I18n';
import { TOAST_DEFAULT_MS } from '../../common/Timing';
import { Song } from '../../model/Song';
import { writeLrcOffset } from '../../model/Lyrics';
import { AudioImportAccess } from '../../service/cache/AudioImportAccess';
import { LyricsCacheAccess } from '../../service/cache/LyricsCacheAccess';
import { LyricsSource } from '../../service/cache/LyricsSource';
import { MusicFolderService } from '../../service/MusicFolderService';
import { LyricsCloudSyncBridge } from './LyricsCloudSyncBridge';
import { LyricsHost } from './LyricsHost';
import { canAdjustLyricsOffset, lyricsOffsetOf } from './LyricsRules';
import { OnlineLyricsMemory } from './OnlineLyricsMemory';

/** 本地 .lrc/偏移操作回调到 LyricsController 的读写口。 */
export interface LyricsLocalFilesOps {
  lyricsContent: (songId: string) => string;
  loadLyricsFromCache: (song: Song) => void;
}

/** 本地 .lrc 选择/应用与歌词文件级偏移读写。 */
export class LyricsLocalFiles {
  private cache: LyricsCacheAccess;
  private imports: AudioImportAccess;
  private host: LyricsHost;
  private onlineLyrics: OnlineLyricsMemory;
  private cloud: LyricsCloudSyncBridge<common.UIAbilityContext>;
  private ops: LyricsLocalFilesOps;

  constructor(cache: LyricsCacheAccess, imports: AudioImportAccess, host: LyricsHost,
    onlineLyrics: OnlineLyricsMemory, cloud: LyricsCloudSyncBridge<common.UIAbilityContext>,
    ops: LyricsLocalFilesOps) {
    this.cache = cache;
    this.imports = imports;
    this.host = host;
    this.onlineLyrics = onlineLyrics;
    this.cloud = cloud;
    this.ops = ops;
  }

  /** 读取指定歌曲缓存歌词的文件级偏移；无歌词返回 0。 */
  readLyricsOffset(songId: string): number {
    const content: string = this.ops.lyricsContent(songId);
    return lyricsOffsetOf(content);
  }

  /** 偏移只对带时间码的歌词有意义。 */
  isLyricsOffsetAvailable(songId: string): boolean {
    const content: string = this.ops.lyricsContent(songId);
    return canAdjustLyricsOffset(content);
  }

  /**
   * 把新的偏移写入缓存歌词文件并立即重载当前曲。
   * 写入前统一清理旧 [offset] 标签，避免重复叠加。
   */
  setLyricsOffset(songId: string, offsetMs: number): boolean {
    const current: Song | undefined = this.host.getCurrentSong();
    if (current !== undefined && current.onlineOnly && current.id === songId) {
      const onlineContent: string = this.onlineLyrics.get(songId);
      if (!canAdjustLyricsOffset(onlineContent)) {
        this.host.showToast(I18n.t('lyrics_offset_unavailable'), TOAST_DEFAULT_MS);
        return false;
      }
      const updated: string = writeLrcOffset(onlineContent, offsetMs);
      this.onlineLyrics.remember(songId, updated, this.onlineLyrics.getSource(songId));
      this.ops.loadLyricsFromCache(current);
      return true;
    }
    const index: number = this.host.indexOfId(songId);
    const content: string = this.cache.loadLyrics(songId);
    if (!canAdjustLyricsOffset(content)) {
      this.host.showToast(I18n.t('lyrics_offset_unavailable'), TOAST_DEFAULT_MS);
      return false;
    }
    const updated: string = writeLrcOffset(content, offsetMs);
    const source: LyricsSource = this.cache.getLyricsSource(songId);
    if (!this.cache.saveLyrics(songId, updated, source.type, source.detail)) {
      this.host.showToast(I18n.t('lyrics_offset_write_failed'), TOAST_DEFAULT_MS);
      return false;
    }
    if (index >= 0) {
      this.cloud.saveLyricsToCloud(this.host.getSongs()[index], updated, source.type, source.detail);
    }
    if (index >= 0 && this.host.getCurrentIndex() === index) {
      this.ops.loadLyricsFromCache(this.host.getSongs()[index]);
    }
    return true;
  }

  /** 手动选择本地 .lrc，覆盖该歌曲当前歌词并记录来源路径。 */
  async pickLocalLyrics(songId: string): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      return;
    }
    const index: number = this.host.indexOfId(songId);
    if (index < 0) {
      return;
    }
    const song: Song = this.host.getSongs()[index];
    try {
      const documentPicker = new picker.DocumentViewPicker(context);
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      options.fileSuffixFilters = [`${I18n.t('lyrics_file_filter')}|.lrc`];
      const uris: string[] = await documentPicker.select(options);
      if (uris.length === 0) {
        return;
      }
      const uri: string = uris[0];
      const key: string = MusicFolderService.dedupKey(uri).toLowerCase();
      if (!key.endsWith('.lrc')) {
        this.host.showToast(I18n.t('choose_lrc'), TOAST_DEFAULT_MS);
        return;
      }
      this.applyLyricsFromUri(song.id, uri);
    } catch (err) {
      Logger.warn('Lyrics', `pick local lyrics failed: ${(err as BusinessError).message}`);
      this.host.showToast(I18n.t('lyrics_select_failed'), TOAST_DEFAULT_MS);
    }
  }

  /** 把指定 .lrc 应用到歌曲；成功返回 true，读取或写入失败由本方法提示。 */
  applyLyricsFromUri(songId: string, uri: string): boolean {
    const index: number = this.host.indexOfId(songId);
    if (index < 0 || uri.length === 0) {
      return false;
    }
    const song: Song = this.host.getSongs()[index];
    if (!this.imports.importLyricsFromUri(uri, song.id)) {
      this.host.showToast(I18n.t('lyrics_read_failed'), TOAST_DEFAULT_MS);
      return false;
    }
    const imported: string = this.cache.loadLyrics(song.id);
    const importedSource: LyricsSource = this.cache.getLyricsSource(song.id);
    if (imported.length > 0) {
      this.host.clearCloudLyricsApplied(song.id);
      this.cloud.saveLyricsToCloud(song, imported, importedSource.type, importedSource.detail);
    }
    this.host.bumpLyricsSourceVersion();
    const currentIndex: number = this.host.getCurrentIndex();
    const songs: Song[] = this.host.getSongs();
    if (currentIndex >= 0 && currentIndex < songs.length && songs[currentIndex].id === song.id) {
      this.ops.loadLyricsFromCache(song);
    }
    this.host.showToast(I18n.t('lyrics_applied'), TOAST_DEFAULT_MS);
    return true;
  }
}
