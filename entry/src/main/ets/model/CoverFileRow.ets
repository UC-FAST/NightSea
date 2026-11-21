/** 云端封面文件行；与 songfiles 相同，二进制存放在 cloudFileDir。 */
export class CoverFileRow {
  songKey: string = '';
  cloudPath: string = '';
  fileName: string = '';
  sizeBytes: number = 0;
  updatedAt: number = 0;
}
