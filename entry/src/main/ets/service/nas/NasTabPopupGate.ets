import { common } from '@kit.AbilityKit';
import { Song } from '../../model/Song';
import { NasImportHost } from './NasImportSession';

/** 包装 NAS 标签页宿主：仅当当前处于 NAS 标签页时转发 Toast，其余能力原样委托。 */
export function gateNasImportHostToNasTab(host: NasImportHost,
  isNasTabPageActive: () => boolean): NasImportHost {
  const gated: NasImportHost = {
    getContext: (): common.UIAbilityContext | undefined => host.getContext(),
    requestNotificationPermission: (): Promise<boolean> => host.requestNotificationPermission(),
    showToast: (message: string, durationMs?: number): void => {
      if (isNasTabPageActive()) {
        host.showToast(message, durationMs);
      }
    },
    isNasTabPageActive: (): boolean => isNasTabPageActive(),
    isImporting: (): boolean => host.isImporting(),
    isMusicFolderSyncing: (): boolean => host.isMusicFolderSyncing(),
    getSongs: (): Song[] => host.getSongs(),
    markNasConnectionsPending: (ids: string[]): void => host.markNasConnectionsPending(ids),
    removeNasConnectionState: (id: string): void => host.removeNasConnectionState(id)
  };
  return gated;
}
