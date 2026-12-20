/**
 * 屏蔽名单状态：按 songKey 记录最近一次屏蔽/取消屏蔽。
 * blocked=false 作为取消屏蔽墓碑，updatedAt 为最近一次操作时间。
 */
export class BlocklistState {
  songKey: string = '';
  title: string = '';
  artist: string = '';
  album: string = '';
  durationSec: number = 0;
  blocked: boolean = false;
  updatedAt: number = 0;
}
