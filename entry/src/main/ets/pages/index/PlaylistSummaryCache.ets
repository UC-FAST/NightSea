/** 歌单行的摘要：歌曲数与首曲封面。摘要不缓存，由 Index 在 build 中即时计算。 */
export class NightSeaPlaylistSummary {
  count: number = 0;
  cover: string = '';
}
