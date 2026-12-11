import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import {
  normalizeWebDavSyncFolder,
  syncFolderKey,
  WebDavSyncFolder
} from '../../model/WebDavSyncFolder';

const PREFS_NAME: string = 'nightsea_webdav_sync';
const KEY_FOLDERS: string = 'folders';

/** NAS 同步源的 Preferences 持久化。 */
export class WebDavSyncFolderStore {
  private prefs: preferences.Preferences | undefined = undefined;

  init(context: common.Context): void {
    if (this.prefs !== undefined) {
      return;
    }
    const options: preferences.Options = { name: PREFS_NAME };
    try {
      this.prefs = preferences.getPreferencesSync(context, options);
    } catch (err) {
      Logger.warn('WebDavSync', `preferences init failed: ${(err as BusinessError).message}`);
    }
  }

  available(): boolean {
    return this.prefs !== undefined;
  }

  load(): WebDavSyncFolder[] {
    const prefs: preferences.Preferences | undefined = this.prefs;
    if (prefs === undefined) {
      return [];
    }
    try {
      const raw: preferences.ValueType = prefs.getSync(KEY_FOLDERS, '[]');
      if (typeof raw !== 'string' || raw.length === 0) {
        return [];
      }
      const parsed: WebDavSyncFolder[] = JSON.parse(raw) as WebDavSyncFolder[];
      if (!Array.isArray(parsed)) {
        return [];
      }
      const result: WebDavSyncFolder[] = [];
      const keys: Set<string> = new Set<string>();
      for (let i = 0; i < parsed.length; i++) {
        const folder: WebDavSyncFolder = normalizeWebDavSyncFolder(parsed[i]);
        if (folder.connectionId.length === 0) {
          continue;
        }
        const key: string = syncFolderKey(folder.connectionId, folder.remotePath);
        if (keys.has(key)) {
          continue;
        }
        keys.add(key);
        result.push(folder);
      }
      return result;
    } catch (err) {
      Logger.warn('WebDavSync', `load folders failed: ${(err as BusinessError).message}`);
      return [];
    }
  }

  save(folders: WebDavSyncFolder[]): void {
    const prefs: preferences.Preferences | undefined = this.prefs;
    if (prefs === undefined) {
      return;
    }
    try {
      prefs.putSync(KEY_FOLDERS, JSON.stringify(folders));
      prefs.flushSync();
    } catch (err) {
      Logger.warn('WebDavSync', `save folders failed: ${(err as BusinessError).message}`);
    }
  }
}
