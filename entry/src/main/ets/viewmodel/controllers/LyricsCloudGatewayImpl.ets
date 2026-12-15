import { common } from '@kit.AbilityKit';
import { Song } from '../../model/Song';
import { AccountService } from '../../service/AccountService';
import { LyricsCacheAccess } from '../../service/cache/LyricsCacheAccess';
import { cloudSyncService } from '../../service/CloudSyncService';
import { lyricsCloudSyncService } from '../../service/LyricsCloudSyncService';
import { LyricsCloudGateway } from './LyricsCloudGateway';

/** 歌词云同步桥的默认实现：直接委托云端单例服务。 */
export class LyricsCloudGatewayImpl implements LyricsCloudGateway<common.UIAbilityContext> {
  didLastSyncInclude(table: string): boolean {
    return cloudSyncService.didLastSyncInclude(table);
  }

  async refreshIfCloudDiffers(context: common.UIAbilityContext, song: Song, cache: LyricsCacheAccess,
    isStillCloudApplied: () => boolean): Promise<boolean> {
    return lyricsCloudSyncService.refreshIfCloudDiffers(context, song, cache, isStillCloudApplied);
  }

  async reconcileLocal(context: common.UIAbilityContext, songs: Song[],
    cache: LyricsCacheAccess): Promise<number> {
    return lyricsCloudSyncService.reconcileLocal(context, songs, cache);
  }

  async materialize(songs: Song[], cache: LyricsCacheAccess): Promise<string[]> {
    return lyricsCloudSyncService.materialize(songs, cache);
  }

  async pull(context: common.UIAbilityContext, song: Song, cache: LyricsCacheAccess,
    force: boolean = false): Promise<boolean> {
    return lyricsCloudSyncService.pull(context, song, cache, force);
  }

  isAvailable(): boolean {
    return AccountService.load().isLoggedIn() &&
      cloudSyncService.isStateLoaded() &&
      cloudSyncService.isEnabled();
  }

  queueSave(context: common.UIAbilityContext | undefined, song: Song, content: string,
    sourceType: string, sourceDetail: string): void {
    lyricsCloudSyncService.queueSave(context, song, content, sourceType, sourceDetail);
  }
}
