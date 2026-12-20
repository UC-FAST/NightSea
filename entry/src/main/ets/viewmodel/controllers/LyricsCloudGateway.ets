import { Song } from '../../model/Song';
import { LyricsCacheAccess } from '../../service/storage/LyricsCacheAccess';

/** 歌词云同步桥依赖的最小云端能力，供实现注入与单测替换。 */
export interface LyricsCloudGateway<TContext> {
  didLastSyncInclude(table: string): boolean;
  refreshIfCloudDiffers(context: TContext, song: Song, cache: LyricsCacheAccess,
    isStillCloudApplied: () => boolean): Promise<boolean>;
  reconcileLocal(context: TContext, songs: Song[], cache: LyricsCacheAccess): Promise<number>;
  materialize(songs: Song[], cache: LyricsCacheAccess): Promise<string[]>;
  pull(context: TContext, song: Song, cache: LyricsCacheAccess, force?: boolean): Promise<boolean>;
  isAvailable(): boolean;
  saveDetached(context: TContext | undefined, song: Song, content: string,
    sourceType: string, sourceDetail: string): void;
}
