export class SongIdPartition {
  next: string[] = [];
  removed: string[] = [];
}

export function collectAddableSongIds(existingIds: string[], candidates: string[],
  isKnown: (id: string) => boolean): string[] {
  const seen: Set<string> = new Set<string>(existingIds);
  const addable: string[] = [];
  for (let i = 0; i < candidates.length; i++) {
    const id: string = candidates[i];
    if (!isKnown(id) || seen.has(id)) {
      continue;
    }
    seen.add(id);
    addable.push(id);
  }
  return addable;
}

export function partitionSongIds(existingIds: string[], removingIds: string[]): SongIdPartition {
  const removeSet: Set<string> = new Set<string>(removingIds);
  const partition: SongIdPartition = new SongIdPartition();
  for (let i = 0; i < existingIds.length; i++) {
    const id: string = existingIds[i];
    if (removeSet.has(id)) {
      partition.removed.push(id);
    } else {
      partition.next.push(id);
    }
  }
  return partition;
}
