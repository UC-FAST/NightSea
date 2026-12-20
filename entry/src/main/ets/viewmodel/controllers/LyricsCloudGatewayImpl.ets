import { common } from '@kit.AbilityKit';
import { Song } from '../../model/Song';
import { AccountService } from '../../service/AccountService';
import { LyricsCacheAccess } from '../../service/storage/LyricsCacheAccess';
import { cloudTableSyncService } from '../../service/CloudTableSyncService';
import { cloudLyricsSyncService } from '../../service/CloudLyricsSyncService';
import { LyricsCloudGateway } from './LyricsCloudGateway';

/** 歌词云同步桥的默认实现：直接委托云端单例服务。 */
export class LyricsCloudGatewayImpl implements LyricsCloudGateway<common.UIAbilityContext> {
  didLastSyncInclude(table: string): boolean {
    return cloudTableSyncService.didLastSyncInclude(table);
  }

  async refreshIfCloudDiffers(context: common.UIAbilityContext, song: Song, cache: LyricsCacheAccess,
    isStillCloudApplied: () => boolean): Promise<boolean> {
    return cloudLyricsSyncService.refreshIfCloudDiffers(context, song, cache, isStillCloudApplied);
  }

  async reconcileLocal(context: common.UIAbilityContext, songs: Song[],
    cache: LyricsCacheAccess): Promise<number> {
    return cloudLyricsSyncService.reconcileLocal(context, songs, cache);
  }

  async materialize(songs: Song[], cache: LyricsCacheAccess): Promise<string[]> {
    return cloudLyricsSyncService.materialize(songs, cache);
  }

  async pull(context: common.UIAbilityContext, song: Song, cache: LyricsCacheAccess,
    force: boolean = false): Promise<boolean> {
    return cloudLyricsSyncService.pull(context, song, cache, force);
  }

  isAvailable(): boolean {
    return AccountService.load().isLoggedIn() &&
      cloudTableSyncService.isStateLoaded() &&
      cloudTableSyncService.isEnabled();
  }

  saveDetached(context: common.UIAbilityContext | undefined, song: Song, content: string,
    sourceType: string, sourceDetail: string): void {
    cloudLyricsSyncService.saveDetached(context, song, content, sourceType, sourceDetail);
  }
}
