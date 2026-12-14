/** 歌词来源：local = 本地同名 .lrc；api = 在线歌词源。 */
export class LyricsSource {
  type: string = '';
  /** 本地歌词为原始路径，在线歌词为源标识（netease/qq/lrclib）。 */
  detail: string = '';

  constructor(type: string = '', detail: string = '') {
    this.type = type;
    this.detail = detail;
  }
}
