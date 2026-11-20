/** 单曲在线歌词来源偏好；仅记录用户手动选择的在线源。 */
export class LyricsSourcePreference {
  /** 本机歌曲稳定键（contentHash 或 meta 键）。 */
  songKey: string = '';
  /** 在线歌词源：netease / qq / lrclib。 */
  source: string = '';
  /** 最近一次选择的时间戳。 */
  updatedAt: number = 0;
}
