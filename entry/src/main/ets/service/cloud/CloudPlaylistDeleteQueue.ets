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

/** 云同步关闭或未登录期间暂存的歌单删除，下次同步前补写本地表。 */
export class CloudPlaylistDeleteQueue {
  private pendingIds: string[] = [];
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
    const ok: boolean = await this.deps.init(context);
    const store: relationalStore.RdbStore | undefined = this.deps.getStore();
    if (!ok || store === undefined) {
      return false;
    }
    const ids: string[] = this.pendingIds.slice();
    try {
      await store.beginTransaction();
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
      await store.commit();
      this.pendingIds = [];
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
  }
}
