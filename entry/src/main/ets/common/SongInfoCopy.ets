import { UNKNOWN_ARTIST } from './Constants';

/** 歌曲信息页复制文本：歌名 - 歌手名；歌手为空或未知时只保留歌名；歌名为空时保留歌手。 */
export function songInfoCopyText(title: string, artist: string): string {
  const cleanTitle: string = title.trim();
  const cleanArtist: string = artist.trim();
  const hasArtist: boolean = cleanArtist.length > 0 && cleanArtist !== UNKNOWN_ARTIST;
  if (cleanTitle.length === 0) {
    return hasArtist ? cleanArtist : '';
  }
  return hasArtist ? `${cleanTitle} - ${cleanArtist}` : cleanTitle;
}
