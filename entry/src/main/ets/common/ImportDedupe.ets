import { Song } from '../model/Song';

export function addToSizeBucket(song: Song, bySize: Map<number, Song[]>): void {
  if (song.size <= 0) {
    return;
  }
  const list: Song[] | undefined = bySize.get(song.size);
  if (list === undefined) {
    bySize.set(song.size, [song]);
  } else {
    list.push(song);
  }
}

export function findMissingByHash(candidates: Song[], contentHash: string, claimed: Set<string>,
  isInLibrary: (id: string) => boolean): Song | undefined {
  for (let i = 0; i < candidates.length; i++) {
    const song: Song = candidates[i];
    if (song.contentHash === contentHash && !claimed.has(song.id) && isInLibrary(song.id)) {
      return song;
    }
  }
  return undefined;
}
