/** 固定歌单「我的收藏」的 id，不可删除；身份判定只允许使用这个 id。 */
export const FAVORITE_PLAYLIST_ID: string = 'favorites';
/**
 * 仅作为新建收藏歌单时写入的默认名。
 * 已经持久化到本地库与云同步表，修改值需要数据迁移；展示走 I18n.displayPlaylistName。
 */
export const FAVORITE_PLAYLIST_DEFAULT_NAME: string = '我的收藏';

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
