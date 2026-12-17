import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { WebDavConnection } from '../../model/WebDavConnection';
import { cloudSyncService } from '../CloudSyncService';
import { TABLE_NAS_CONNECTIONS } from '../cloud/CloudTableDefinitions';
import { WebDavClient } from './WebDavClient';
import { WebDavConnectionStore } from './WebDavConnectionStore';
import { WebDavSecretStore } from './WebDavSecretStore';
import { WebDavStreamSource } from './WebDavStreamSource';
import { findSavedWebDavConnection } from './WebDavStreamRules';
import { DlnaClient } from '../dlna/DlnaClient';
import { isDlnaConnection } from '../dlna/DlnaConnectionRules';

export class WebDavConnectionSaveResult {
  saved: boolean = false;
  connections: WebDavConnection[] = [];
  secretSaveFailed: boolean = false;
  changed: boolean = false;
}

export enum WebDavCloudPullResult {
  SUCCESS = 0,
  DISABLED = 1,
  FAILED = 2
}

const CLOUD_PULL_TIMEOUT_MS: number = 30000;

/** WebDAV 连接列表与密码的读写；状态由 controller 持有。 */
export class WebDavConnectionRepository {
  private readonly store: WebDavConnectionStore = new WebDavConnectionStore();
  private readonly passwordCache: Map<string, string> = new Map<string, string>();

  load(context: common.UIAbilityContext): WebDavConnection[] {
    this.store.init(context);
    return this.store.load();
  }

  clearPasswords(): void {
    this.passwordCache.clear();
  }

  async save(context: common.UIAbilityContext | undefined, current: WebDavConnection[],
    normalized: WebDavConnection, password: string): Promise<WebDavConnectionSaveResult> {
    const result: WebDavConnectionSaveResult = new WebDavConnectionSaveResult();
    if (context === undefined) {
      return result;
    }
    this.store.init(context);
    if (!this.store.available()) {
      return result;
    }
    if (normalized.id.length === 0) {
      normalized.id = this.store.generateId();
    }
    const existingPassword: string = password.length > 0 ? password : await this.passwordFor(normalized.id);
    // 本机已有密码，或云端已标记有密码（本机尚未同步）时，继续保留 hasPassword=true。
    normalized.hasPassword = existingPassword.length > 0 || normalized.hasPassword;
    this.passwordCache.set(normalized.id, existingPassword);
    if (existingPassword.length > 0) {
      try {
        await WebDavSecretStore.save(normalized.id, existingPassword);
      } catch (err) {
        const error: BusinessError = err as BusinessError;
        Logger.warn('WebDav', `save secret failed: ${error.code} ${error.message}`);
        result.secretSaveFailed = true;
      }
    }
    const next: WebDavConnection[] = [];
    for (let i = 0; i < current.length; i++) {
      if (current[i].id !== normalized.id) {
        next.push(current[i]);
      }
    }
    next.push(normalized);
    next.sort((a: WebDavConnection, b: WebDavConnection): number => a.name.localeCompare(b.name));
    result.changed = this.store.save(next);
    this.requestCloudSync(context);
    result.saved = true;
    result.connections = next;
    return result;
  }

  removeConnections(context: common.UIAbilityContext | undefined,
    current: WebDavConnection[], connection: WebDavConnection): WebDavConnection[] {
    const next: WebDavConnection[] = [];
    for (let i = 0; i < current.length; i++) {
      if (current[i].id !== connection.id) {
        next.push(current[i]);
      }
    }
    if (this.store.available()) {
      this.store.save(next);
    }
    this.passwordCache.delete(connection.id);
    this.requestCloudSync(context);
    return next;
  }

  /** 强制重写本机 NAS 连接行；同步由调用方统一加入表列表。 */
  forceUpload(context: common.UIAbilityContext | undefined): number {
    if (context === undefined) {
      return -1;
    }
    this.store.init(context);
    if (!this.store.available()) {
      return -1;
    }
    return this.store.forceUpload(this.store.load());
  }

  /** 云优先拉取 NAS 连接表并等待同步结束；仅用于连接管理页下拉刷新。 */
  async pullFromCloud(context: common.UIAbilityContext | undefined): Promise<WebDavCloudPullResult> {
    if (context === undefined) {
      return WebDavCloudPullResult.FAILED;
    }
    if (!cloudSyncService.isEnabled()) {
      return WebDavCloudPullResult.DISABLED;
    }
    if (!cloudSyncService.hasNasConnectionTable()) {
      return WebDavCloudPullResult.FAILED;
    }
    try {
      const ok: boolean = await cloudSyncService.syncTablesNowAndWait(
        context,
        [TABLE_NAS_CONNECTIONS],
        CLOUD_PULL_TIMEOUT_MS,
        relationalStore.SyncMode.SYNC_MODE_CLOUD_FIRST
      );
      return ok ? WebDavCloudPullResult.SUCCESS : WebDavCloudPullResult.FAILED;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('WebDav', `pull connections from cloud failed: ${err.code} ${err.message}`);
      return WebDavCloudPullResult.FAILED;
    }
  }

  private requestCloudSync(context: common.UIAbilityContext | undefined): void {
    if (context === undefined || !cloudSyncService.hasNasConnectionTable()) {
      return;
    }
    cloudSyncService.syncNow(context, relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST,
      [TABLE_NAS_CONNECTIONS]).catch((err: BusinessError) => {
      Logger.warn('WebDav', `sync connections failed: ${err.code} ${err.message}`);
    });
  }

  async removeSecret(connectionId: string): Promise<void> {
    await WebDavSecretStore.remove(connectionId);
  }

  async passwordFor(connectionId: string): Promise<string> {
    if (connectionId.length === 0) {
      return '';
    }
    const cached: string | undefined = this.passwordCache.get(connectionId);
    if (cached !== undefined) {
      return cached;
    }
    try {
      const password: string = await WebDavSecretStore.load(connectionId);
      this.passwordCache.set(connectionId, password);
      return password;
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      Logger.warn('WebDav', `load secret failed: ${error.code} ${error.message}`);
      return '';
    }
  }

  async streamSource(connection: WebDavConnection, remotePath: string): Promise<WebDavStreamSource> {
    if (isDlnaConnection(connection)) {
      const dlnaClient: DlnaClient = new DlnaClient(connection);
      try {
        return await dlnaClient.streamSource(remotePath);
      } finally {
        dlnaClient.close();
      }
    }
    const password: string = await this.passwordFor(connection.id);
    const client: WebDavClient = new WebDavClient(connection, password);
    return client.streamSource(remotePath);
  }

  /** 解析任意已保存连接的在线播放地址；不要求当前正在浏览该连接。 */
  async streamSourceFor(connections: WebDavConnection[], connectionId: string,
    remotePath: string): Promise<WebDavStreamSource | undefined> {
    const connection: WebDavConnection | undefined = findSavedWebDavConnection(connectionId, connections);
    if (connection === undefined) {
      return undefined;
    }
    return this.streamSource(connection, remotePath);
  }
}
