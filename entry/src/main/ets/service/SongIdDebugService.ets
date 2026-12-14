import { CacheService } from './CacheService';
import { PreferenceAccess } from '../common/PreferenceAccess';

/** 歌曲 ID 与歌单 ID 方案快照，仅供隐藏调试面板使用。 */
export class SongIdDebugInfo {
  songId: string = '';
  isUuid: boolean = false;
  playlistScheme: number = 1;
}

/** 读取歌曲/歌单 ID 相关的持久化状态，不做文案格式化。 */
export class SongIdDebugService {
  static collect(songId: string): SongIdDebugInfo {
    const info: SongIdDebugInfo = new SongIdDebugInfo();
    const cache: PreferenceAccess = CacheService.getInstance();
    info.songId = songId;
    info.isUuid = CacheService.isUuid(songId);
    info.playlistScheme = cache.getNumber('playlistIdScheme', 1);
    return info;
  }
}
