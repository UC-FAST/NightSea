import { scanLoudnessFileSync, scanTrackNumberFileSync } from './TagScanCore';

/** TaskPool 响度标签扫描任务：返回 `source|gainDb|peak`，空串表示无标签或读取失败。 */
@Concurrent
export function scanLoudnessTask(filePath: string): string {
  return scanLoudnessFileSync(filePath);
}

/** TaskPool 音轨号扫描任务：返回内嵌音轨号，找不到或失败返回 0。 */
@Concurrent
export function scanTrackNumberTask(filePath: string): number {
  return scanTrackNumberFileSync(filePath);
}
