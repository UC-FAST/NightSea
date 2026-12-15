import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { TABLE_PLAYLISTS, TABLE_PLAYLIST_MEMBERS } from './CloudTableDefinitions';

interface CloudPlaylistDeleteQueueDeps {
  init: (context: common.UIAbilityContext) => Promise<boolean>;
  getStore: () => relationalStore.RdbStore | undefined;
  save: (context: common.UIAbilityContext, ids: string[]) => void;
}

/** 过滤本次已提交的 id，保留 flush 期间新入队的删除。 */
export function pendingIdsWithoutFlushed(pending: string[], flushed: string[]): string[] {
  const remaining: string[] = [];
  for (let i = 0; i < pending.length; i++) {
    if (flushed.indexOf(pending[i]) < 0) {
      remaining.push(pending[i]);
    }
  }
  return remaining;
}

/** 云同步关闭或未登录期间暂存的歌单删除，下次同步前补写本地表。 */
export class CloudPlaylistDeleteQueue {
  private pendingIds: string[] = [];
  private flushing: boolean = false;
  private deps: CloudPlaylistDeleteQueueDeps;

  constructor(deps: CloudPlaylistDeleteQueueDeps) {
    this.deps = deps;
  }

  load(ids: string[]): void {
    this.pendingIds = ids.slice();
  }

  enqueue(context: common.UIAbilityContext, id: string): void {
    if (id.length === 0 || this.pendingIds.indexOf(id) >= 0) {
      return;
    }
    this.pendingIds.push(id);
    this.deps.save(context, this.pendingIds);
    Logger.info('CloudSync', `playlist delete queued: ${id}`);
  }

  async flush(context: common.UIAbilityContext): Promise<boolean> {
    if (this.pendingIds.length === 0) {
      return true;
    }
    if (this.flushing) {
      return false;
    }
    this.flushing = true;
    try {
      const ok: boolean = await this.deps.init(context);
      const store: relationalStore.RdbStore | undefined = this.deps.getStore();
      if (!ok || store === undefined) {
        return false;
      }
      const ids: string[] = this.pendingIds.slice();
      try {
        store.beginTransaction();
        for (const id of ids) {
          const playlistPredicates: relationalStore.RdbPredicates =
            new relationalStore.RdbPredicates(TABLE_PLAYLISTS);
          playlistPredicates.equalTo('id', id);
          await store.delete(playlistPredicates);
          const memberPredicates: relationalStore.RdbPredicates =
            new relationalStore.RdbPredicates(TABLE_PLAYLIST_MEMBERS);
          memberPredicates.equalTo('playlistId', id);
          await store.delete(memberPredicates);
        }
        store.commit();
        this.pendingIds = pendingIdsWithoutFlushed(this.pendingIds, ids);
        this.deps.save(context, this.pendingIds);
        Logger.info('CloudSync', `pending playlist deletes flushed: ${ids.length}`);
        return true;
      } catch (error) {
        try {
          store.rollBack();
        } catch (rollbackError) {
          Logger.warn('CloudSync', 'flush playlist deletes rollback failed');
        }
        const err = error as BusinessError;
        Logger.warn('CloudSync', `flush playlist deletes failed: ${err.code} ${err.message}`);
        return false;
      }
    } finally {
      this.flushing = false;
    }
  }
}
