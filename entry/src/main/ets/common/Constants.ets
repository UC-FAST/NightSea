/**
 * 以下 UNKNOWN_* / UNNAMED_PLAYLIST_NAME / ROOT_FOLDER_NAME 是**写库与比较用的规范数据值**，
 * 不是展示文案。展示必须走 I18n.displayArtist / displayAlbum / displaySongTitle /
 * displayFolderName / displayPlaylistName；直接显示这些常量会把中文泄漏到英文界面。
 */
export const UNKNOWN_ARTIST: string = '未知歌手';
export const UNKNOWN_ALBUM: string = '未知专辑';
export const UNKNOWN_SONG: string = '未知歌曲';
export const UNNAMED_PLAYLIST_NAME: string = '未命名歌单';
export const ROOT_FOLDER_NAME: string = '音乐';

/** 通用目录名：不参与歌手/专辑/文件夹的具体分类，统一按「其他」处理。 */
export const GENERIC_FOLDER_ALIASES: string[] = [
  'download', 'downloads', 'misc', 'other', '其他', '其它', 'unknown'
];

/** 时间与容量换算常量，避免业务代码散落裸数字。 */
export const MS_PER_SECOND: number = 1000;
export const SECONDS_PER_MINUTE: number = 60;
export const MS_PER_MINUTE: number = MS_PER_SECOND * SECONDS_PER_MINUTE;
export const BYTES_PER_KB: number = 1024;
export const BYTES_PER_MB: number = BYTES_PER_KB * 1024;
