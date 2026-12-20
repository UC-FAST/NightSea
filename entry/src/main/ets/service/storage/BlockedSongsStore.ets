import { BlockedState } from '../../model/BlockedState';

/** 屏蔽名单读写；由 LibraryStorageService 暴露的领域访问对象实现。 */
export interface BlockedSongsStore {
  didBlockedStatesLoadFail(): boolean;
  didBlockedIdsLoadFail(): boolean;
  loadBlockedStates(): BlockedState[];
  saveBlockedStates(states: BlockedState[]): void;
  loadBlockedIds(): string[];
  saveBlockedIds(ids: string[]): void;
  loadBlockedStatesFromPrefs(): BlockedState[];
  saveBlockedStatesToPrefs(states: BlockedState[]): void;
}
