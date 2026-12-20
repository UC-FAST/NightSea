import { BlocklistState } from '../../model/BlocklistState';

/** 屏蔽名单读写；由 LibraryStorageService 暴露的领域访问对象实现。 */
export interface BlocklistSongsStore {
  didBlocklistStatesLoadFail(): boolean;
  didBlocklistIdsLoadFail(): boolean;
  loadBlocklistStates(): BlocklistState[];
  saveBlocklistStates(states: BlocklistState[]): void;
  loadBlocklistIds(): string[];
  saveBlocklistIds(ids: string[]): void;
  loadBlocklistStatesFromPrefs(): BlocklistState[];
  saveBlocklistStatesToPrefs(states: BlocklistState[]): void;
}
