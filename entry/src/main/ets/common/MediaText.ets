import { I18n } from './I18n';

/** 歌曲副标题：歌手 + 可选专辑。 */
export function songSubtitle(artist: string, album: string): string {
  const name: string = I18n.displayArtist(artist);
  return album.length > 0 ? `${name} - ${I18n.displayAlbum(album)}` : name;
}

/** 集合副标题：副标题与数量二选一或拼接。 */
export function collectionSecondaryText(subtitle: string, countText: string): string {
  if (subtitle.length > 0 && countText.length > 0) {
    return `${subtitle} - ${countText}`;
  }
  return subtitle.length > 0 ? subtitle : countText;
}

/** 歌曲标题/副标题是否使用主色高亮。 */
export function songTextHighlighted(isCurrent: boolean, selectable: boolean, highlighted: boolean): boolean {
  return (isCurrent && !selectable) || highlighted;
}

/** 歌曲封面是否显示正在播放角标。 */
export function songPlayingBadgeVisible(isCurrent: boolean, selectable: boolean): boolean {
  return isCurrent && !selectable;
}
