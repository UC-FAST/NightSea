/** 空扫描结果保护：已有歌曲但本次一个都没扫到，视为权限/挂载异常。 */
export function shouldKeepEmptyScan(scannedCount: number, existingCount: number): boolean {
  return scannedCount === 0 && existingCount > 0;
}

/** 部分结果保护：曲库较大但只扫到不足比例的文件，同样不做删除。 */
export function shouldKeepPartialScan(scannedCount: number, existingCount: number,
  minExisting: number, ratio: number): boolean {
  return existingCount >= minExisting && scannedCount * ratio < existingCount;
}

/** 侧车歌词覆盖判定：无歌词，或原来源就是同一个 .lrc 时才允许覆盖。 */
export function shouldReplaceLyrics(hasLyrics: boolean, sourceType: string,
  oldKey: string, newKey: string): boolean {
  if (!hasLyrics) {
    return true;
  }
  if (sourceType !== 'local') {
    return false;
  }
  return oldKey.length > 0 && oldKey === newKey;
}
