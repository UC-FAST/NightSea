/**
 * 云端歌词行。
 * songKey 与 songmeta/songfiles 一致；content 为完整 LRC 文本，cleared=1 表示用户清除墓碑。
 */
export class SongLyricRow {
  songKey: string = '';
  content: string = '';
  sourceType: string = '';
  sourceDetail: string = '';
  cleared: boolean = false;
  updatedAt: number = 0;
}
