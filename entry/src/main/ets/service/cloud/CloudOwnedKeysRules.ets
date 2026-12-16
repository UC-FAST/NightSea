/** 合并已有与本次期望的 owned keys：partial 上传不得丢失其它歌曲的归属记录。 */
export function mergeOwnedSongKeys(existing: Set<string>, desired: Set<string>): Set<string> {
  const merged: Set<string> = new Set<string>();
  existing.forEach((key: string) => {
    if (key.length > 0) {
      merged.add(key);
    }
  });
  desired.forEach((key: string) => {
    if (key.length > 0) {
      merged.add(key);
    }
  });
  return merged;
}
