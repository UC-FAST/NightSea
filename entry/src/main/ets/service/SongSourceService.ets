import { fileIo, fileUri } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Song } from '../model/Song';
import { MusicFolderService } from './MusicFolderService';

/**
 * 源文件直连访问：
 * - 新导入歌曲直接引用 Picker 返回的原文件，不复制到沙箱；
 * - 文件夹来源激活已持久化的文件夹授权，单文件来源激活文件授权；
 * - 打开时优先 filePath，再尝试 sourcePath / FileUri 解析路径。
 */
export class SongSourceService {
  private static activatedUris: Set<string> = new Set<string>();

  /** 把 file:// URI 转成可直接交给 fileIo 的本地路径；非文件 URI 返回空串。 */
  static directPath(uri: string): string {
    if (!uri.startsWith('file://')) {
      return '';
    }
    try {
      const parsed: fileUri.FileUri = new fileUri.FileUri(uri);
      return parsed.path.length > 0 ? parsed.path : '';
    } catch (err) { // silent-ok: FileUri 解析失败时由调用方回退复制
      return '';
    }
  }

  /** 激活歌曲来源的持久读授权；失败不缓存，后续可重试。 */
  static async ensureAccess(song: Song): Promise<void> {
    const target: string = song.sourceFolder.startsWith('file://')
      ? song.sourceFolder : song.sourcePath;
    if (!target.startsWith('file://') || SongSourceService.activatedUris.has(target)) {
      return;
    }
    const activated: boolean = await MusicFolderService.activatePermission(target);
    if (activated) {
      SongSourceService.activatedUris.add(target);
    }
  }

  /** 启动后后台激活直连歌曲授权，保证重启后封面/分享/播放可访问。 */
  static async activateSongs(songs: Song[]): Promise<void> {
    for (let i = 0; i < songs.length; i++) {
      if (songs[i].cloudOnly) {
        continue;
      }
      await SongSourceService.ensureAccess(songs[i]);
    }
  }

  /** 只读打开歌曲源文件：优先直连路径，再回退来源 URI。 */
  static openReadOnly(song: Song): fileIo.File {
    const candidates: string[] = [];
    SongSourceService.addCandidate(candidates, song.filePath);
    SongSourceService.addCandidate(candidates, song.sourcePath);
    SongSourceService.addCandidate(candidates, SongSourceService.directPath(song.sourcePath));
    let lastError: Error = new Error('open audio source failed');
    for (let i = 0; i < candidates.length; i++) {
      try {
        return fileIo.openSync(candidates[i], fileIo.OpenMode.READ_ONLY);
      } catch (err) {
        lastError = new Error((err as BusinessError).message);
      }
    }
    throw lastError;
  }

  /** 删除单文件直连歌曲时回收其持久授权；文件夹授权由文件夹移除流程处理。 */
  static release(song: Song): void {
    // 文件夹来源的 sourceFolder 是 file:// 文件夹 URI，授权由文件夹整体保留/撤销。
    if (song.sourceFolder.startsWith('file://') || !song.sourcePath.startsWith('file://')) {
      return;
    }
    SongSourceService.activatedUris.delete(song.sourcePath);
    void MusicFolderService.revokePermission(song.sourcePath);
  }

  private static addCandidate(list: string[], value: string): void {
    if (value.length > 0 && list.indexOf(value) < 0) {
      list.push(value);
    }
  }
}
