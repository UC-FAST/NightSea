import { Song } from '../model/Song';

export class SongRemovalSplit {
  removed: Song[] = [];
  remaining: Song[] = [];
}

export function splitSongsByIds(songs: Song[], ids: string[]): SongRemovalSplit {
  const removeSet: Set<string> = new Set<string>(ids);
  const split: SongRemovalSplit = new SongRemovalSplit();
  for (let i = 0; i < songs.length; i++) {
    const song: Song = songs[i];
    if (removeSet.has(song.id)) {
      split.removed.push(song);
    } else {
      split.remaining.push(song);
    }
  }
  return split;
}

export function isRemovingCurrent(currentId: string, ids: string[]): boolean {
  if (currentId.length === 0) {
    return false;
  }
  return ids.indexOf(currentId) >= 0;
}

export function nextIndexAfterRemoval(oldIndex: number, remainingCount: number): number {
  if (remainingCount <= 0) {
    return -1;
  }
  return Math.max(0, Math.min(oldIndex, remainingCount - 1));
}
