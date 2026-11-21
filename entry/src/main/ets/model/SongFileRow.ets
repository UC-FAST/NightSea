/**
 * 上传到云端的歌曲音频行。
 * songKey 与 SongMetaRow.songKey 一致，cloudPath 指向云存储中的音频对象。
 */
export class SongFileRow {
  songKey: string = '';
  fileName: string = '';
  sizeBytes: number = 0;
  updatedAt: number = 0;
  cloudPath: string = '';
}
