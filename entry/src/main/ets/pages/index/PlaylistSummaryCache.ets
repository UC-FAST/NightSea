import { Playlist, FAVORITE_PLAYLIST_ID } from '../../model/Playlist';
import { Song } from '../../model/Song';
import { firstCoverPath } from '../../common/CoverUtil';

export class NightSeaPlaylistSummary {
  count: number = 0;
  cover: string = '';
}

/** 歌单摘要缓存：歌单/屏蔽/曲库/封面版本变化时整体重算。 */
export class PlaylistSummaryCache {
  private summaries: Map<string, NightSeaPlaylistSummary> = new Map<string, NightSeaPlaylistSummary>();
  private key: string = '';

  ensure(key: string, playlists: Playlist[], songsOf: (playlistId: string) => Song[]): void {
    if (key === this.key) {
      return;
    }
    this.key = key;
    this.summaries.clear();
    for (let i = 0; i < playlists.length; i++) {
      const playlist: Playlist = playlists[i];
      const songs: Song[] = songsOf(playlist.id);
      const summary: NightSeaPlaylistSummary = new NightSeaPlaylistSummary();
      summary.count = songs.length;
      summary.cover = playlist.id === FAVORITE_PLAYLIST_ID ? '' : firstCoverPath(songs);
      this.summaries.set(playlist.id, summary);
    }
  }

  get(playlist: Playlist): NightSeaPlaylistSummary {
    const cached: NightSeaPlaylistSummary | undefined = this.summaries.get(playlist.id);
    return cached !== undefined ? cached : new NightSeaPlaylistSummary();
  }
}
