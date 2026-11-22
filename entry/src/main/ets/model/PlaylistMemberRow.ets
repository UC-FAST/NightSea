/** 歌单成员同步行：member=1 加入，member=0 为移除墓碑。 */
export class PlaylistMemberRow {
  id: string = '';
  playlistId: string = '';
  songKey: string = '';
  member: number = 0;
  updatedAt: number = 0;
}
