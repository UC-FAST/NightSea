/** 固定歌单「我的收藏」的 id 与名称，不可删除。 */
export const FAVORITE_PLAYLIST_ID: string = 'favorites';
export const FAVORITE_PLAYLIST_NAME: string = '我的收藏';

/**
 * 用户自建歌单。
 * songIds 引用本机 Song.id。
 */
export class Playlist {
  id: string = '';
  name: string = '';
  songIds: string[] = [];
  createdAt: number = 0;
  updatedAt: number = 0;
}
