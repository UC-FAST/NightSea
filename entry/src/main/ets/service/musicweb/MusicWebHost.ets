import { WebLibrarySong } from './MusicWebPayloads';
import { WebQuizSong } from './MusicWebQuiz';

/** 一次曲库快照：可播歌曲（App 当前排序）+ 修订号 + 低功耗标记。 */
export interface MusicWebLibrarySnapshot {
  rev: string;
  lowPower: boolean;
  songs: WebLibrarySong[];
}

/** 已打开的音频文件句柄；服务器按偏移读取并在结束时调用 close。 */
export interface MusicWebAudioFile {
  fd: number;
  size: number;
  contentType: string;
  close: () => void;
}

/**
 * HTTP 服务器所需的数据与资源访问口；由 App 侧（PlayerViewModel 宿主）实现，
 * 服务器本身不直接依赖 PlayerViewModel。
 */
export interface MusicWebHost {
  librarySnapshot: () => MusicWebLibrarySnapshot;
  /** 歌曲不存在返回 undefined；存在但无歌词返回 hasLyrics=false 的 JSON。 */
  lyricsJson: (songId: string) => string | undefined;
  /**
   * 按网页临时指定的在线源（netease / qq）查询歌词并返回 WebLyricsPayload JSON；
   * 歌曲不存在/不可播返回 undefined；无匹配或网络失败返回 200 载荷（networkFailed 区分）。
   * 仅查询并返回，不写回 App 歌词缓存、云端或来源偏好。
   */
  sourceLyricsJson: (songId: string, source: string) => Promise<string | undefined>;
  /** 封面文件路径；未知歌曲或无封面返回空串（未知歌曲先由 songExists 拦下）。 */
  coverPathFor: (songId: string) => string;
  /** 默认封面 PNG 路径；失败返回空串。 */
  defaultCoverPath: () => Promise<string>;
  /** 打开音频源文件；未知歌曲或打开失败返回 undefined。 */
  openAudio: (songId: string) => Promise<MusicWebAudioFile | undefined>;
  songExists: (songId: string) => boolean;
  /** 设置收藏状态：返回设置后的状态；未知歌曲返回 undefined。 */
  setFavorite: (songId: string, favorite: boolean) => boolean | undefined;
  /** 读取 rawfile 内静态网页资源（带缓存）。 */
  staticAsset: (rawPath: string) => Uint8Array | undefined;
  /** 答题鉴权用曲库事实（仅可播歌曲）：歌名/歌手展示 + 收藏与播放统计。 */
  quizCatalog: () => WebQuizSong[];
}
