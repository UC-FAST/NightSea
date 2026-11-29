import { Song } from '../model/Song';

export function isCoverStillReferenced(path: string, exceptSongId: string, songsInUse: Song[]): boolean {
  if (path.length === 0) {
    return false;
  }
  for (let i = 0; i < songsInUse.length; i++) {
    const song: Song = songsInUse[i];
    if (song.id !== exceptSongId && song.coverPath === path) {
      return true;
    }
  }
  return false;
}
