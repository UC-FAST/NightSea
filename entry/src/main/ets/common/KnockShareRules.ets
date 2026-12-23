import { Song } from '../model/Song';

export function isKnockShareableSong(song: Song | undefined): boolean {
  return song !== undefined && !song.remoteOnly && !song.cloudOnly && song.filePath.length > 0;
}
