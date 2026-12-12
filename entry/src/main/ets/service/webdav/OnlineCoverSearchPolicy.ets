/** NAS 在线歌曲是否允许联网搜索封面；禁止把文件名/NAS 路径当查询词。 */
export function shouldSearchOnlineCover(title: string, artist: string, coverPath: string,
  fallbackTitle: string, fallbackArtist: string): boolean {
  if (coverPath.trim().length > 0) {
    return false;
  }
  const cleanTitle: string = title.trim();
  const cleanArtist: string = artist.trim();
  if (cleanTitle.length === 0 || cleanArtist.length === 0) {
    return false;
  }
  if (fallbackTitle.trim().length > 0 && cleanTitle === fallbackTitle.trim()) {
    return false;
  }
  if (fallbackArtist.trim().length > 0 && cleanArtist === fallbackArtist.trim()) {
    return false;
  }
  return true;
}
