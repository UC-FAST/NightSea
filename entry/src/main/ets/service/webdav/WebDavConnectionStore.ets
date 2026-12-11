import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { Logger } from '../../common/Logger';
import {
  isValidWebDavConnection,
  normalizeWebDavConnection,
  WebDavConnection
} from '../../model/WebDavConnection';

const PREFS_NAME: string = 'nightsea_webdav';
const KEY_CONNECTIONS: string = 'connections';

/** WebDAV 连接元数据持久化；密码不在这里保存。 */
export class WebDavConnectionStore {
  private prefs: preferences.Preferences | undefined = undefined;

  init(context: common.Context): void {
    if (this.prefs !== undefined) {
      return;
    }
    const options: preferences.Options = { name: PREFS_NAME };
    try {
      this.prefs = preferences.getPreferencesSync(context, options);
    } catch (err) {
      Logger.warn('WebDav', `preferences init failed: ${(err as BusinessError).message}`);
    }
  }

  available(): boolean {
    return this.prefs !== undefined;
  }

  load(): WebDavConnection[] {
    const prefs: preferences.Preferences | undefined = this.prefs;
    if (prefs === undefined) {
      return [];
    }
    try {
      const raw: preferences.ValueType = prefs.getSync(KEY_CONNECTIONS, '[]');
      if (typeof raw !== 'string' || raw.length === 0) {
        return [];
      }
      const parsed: WebDavConnection[] = JSON.parse(raw) as WebDavConnection[];
      if (!Array.isArray(parsed)) {
        return [];
      }
      const result: WebDavConnection[] = [];
      for (let i = 0; i < parsed.length; i++) {
        const connection: WebDavConnection = normalizeWebDavConnection(parsed[i]);
        if (connection.id.length === 0) {
          connection.id = util.generateRandomUUID();
        }
        if (!isValidWebDavConnection(connection)) {
          continue;
        }
        result.push(connection);
      }
      return result;
    } catch (err) {
      Logger.warn('WebDav', `load connections failed: ${(err as BusinessError).message}`);
      return [];
    }
  }

  save(connections: WebDavConnection[]): void {
    const prefs: preferences.Preferences | undefined = this.prefs;
    if (prefs === undefined) {
      return;
    }
    try {
      prefs.putSync(KEY_CONNECTIONS, JSON.stringify(connections));
      prefs.flushSync();
    } catch (err) {
      Logger.warn('WebDav', `save connections failed: ${(err as BusinessError).message}`);
    }
  }

  generateId(): string {
    return util.generateRandomUUID();
  }
}
