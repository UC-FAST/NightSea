import { describe, expect, it } from '@ohos/hypium';
import { common } from '@kit.AbilityKit';
import { Song } from '../main/ets/model/Song';
import { NasImportHost } from '../main/ets/service/nas/NasImportSession';
import { gateNasImportHostToNasTab } from '../main/ets/service/nas/NasTabPopupGate';

class NasGateHostState {
  toasts: string[] = [];
  durations: number[] = [];
  markedIds: string[] = [];
  removedIds: string[] = [];
  importing: boolean = false;
  syncing: boolean = false;
  songs: Song[] = [];
  permissionCalls: number = 0;
}

function createNasHost(state: NasGateHostState): NasImportHost {
  const host: NasImportHost = {
    getContext: (): common.UIAbilityContext | undefined => undefined,
    requestNotificationPermission: (): Promise<boolean> => {
      state.permissionCalls++;
      return Promise.resolve(true);
    },
    showToast: (message: string, durationMs?: number): void => {
      state.toasts.push(message);
      state.durations.push(durationMs !== undefined ? durationMs : -1);
    },
    isNasTabPageActive: (): boolean => true,
    isImporting: (): boolean => state.importing,
    isMusicFolderSyncing: (): boolean => state.syncing,
    getSongs: (): Song[] => state.songs,
    markNasConnectionsPending: (ids: string[]): void => {
      for (let i = 0; i < ids.length; i++) {
        state.markedIds.push(ids[i]);
      }
    },
    removeNasConnectionState: (id: string): void => {
      state.removedIds.push(id);
    }
  };
  return host;
}

export default function nasTabPopupGateTest() {
  describe('nas_tab_popup_gate', () => {
    it('gates_toasts_by_nas_tab_activity', 0, () => {
      const state: NasGateHostState = new NasGateHostState();
      const base: NasImportHost = createNasHost(state);
      let active: boolean = false;
      const gated: NasImportHost = gateNasImportHostToNasTab(base, (): boolean => active);
      gated.showToast('nas failed', 100);
      expect(state.toasts.length).assertEqual(0);
      active = true;
      gated.showToast('nas failed', 100);
      expect(state.toasts.length).assertEqual(1);
      expect(state.toasts[0]).assertEqual('nas failed');
      expect(state.durations[0]).assertEqual(100);
      active = false;
      gated.showToast('nas failed again', 200);
      expect(state.toasts.length).assertEqual(1);
    });

    it('delegates_non_toast_host_capabilities', 0, () => {
      const state: NasGateHostState = new NasGateHostState();
      state.importing = true;
      state.syncing = true;
      state.songs = [new Song()];
      const base: NasImportHost = createNasHost(state);
      let active: boolean = false;
      const gated: NasImportHost = gateNasImportHostToNasTab(base, (): boolean => active);
      expect(gated.isNasTabPageActive()).assertFalse();
      active = true;
      expect(gated.isNasTabPageActive()).assertTrue();
      expect(gated.getContext() === undefined).assertTrue();
      expect(gated.isImporting()).assertTrue();
      expect(gated.isMusicFolderSyncing()).assertTrue();
      expect(gated.getSongs().length).assertEqual(1);
      gated.markNasConnectionsPending(['c1', 'c2']);
      gated.removeNasConnectionState('c1');
      expect(state.markedIds.length).assertEqual(2);
      expect(state.markedIds[1]).assertEqual('c2');
      expect(state.removedIds.length).assertEqual(1);
      expect(state.removedIds[0]).assertEqual('c1');
      const permission: Promise<boolean> = gated.requestNotificationPermission();
      expect(permission !== undefined).assertTrue();
      expect(state.permissionCalls).assertEqual(1);
    });
  });
}
