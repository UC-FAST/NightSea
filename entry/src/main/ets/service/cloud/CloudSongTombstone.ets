import { SongMetaRow } from '../../model/SongMetaRow';

/** songmeta.contentHash 的删除墓碑标记；含该标记的行代表歌曲已删除。 */
export const SONG_DELETED_MARKER: string = '__nightsea_deleted__';

export function isDeletedSongMeta(meta: SongMetaRow): boolean {
  return meta.contentHash === SONG_DELETED_MARKER;
}

export function buildDeletedSongMeta(songKey: string, now: number): SongMetaRow {
  const meta: SongMetaRow = new SongMetaRow();
  meta.songKey = songKey;
  meta.contentHash = SONG_DELETED_MARKER;
  meta.updatedAt = now;
  return meta;
}
