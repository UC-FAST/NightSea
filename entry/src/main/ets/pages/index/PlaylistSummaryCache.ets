/** 歌单行的摘要：歌曲数与首曲封面。摘要不缓存，由 Index 的 @Computed 统一计算。 */
export class NightSeaPlaylistSummary {
  count: number = 0;
  cover: string = '';
}

/** 空摘要常量：避免逐行 new。 */
export const EMPTY_PLAYLIST_SUMMARY: NightSeaPlaylistSummary = new NightSeaPlaylistSummary();
