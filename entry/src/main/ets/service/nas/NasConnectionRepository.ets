import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { NasConnection } from '../../model/NasConnection';
import { isSmbConnection } from '../../common/SmbRules';
import { smbHttpBridge } from '../smb/SmbHttpBridge';
import { cloudTableSyncService } from '../CloudTableSyncService';
import { TABLE_NAS_CONNECTIONS } from '../cloud/CloudTableDefinitions';
import { NasClient } from './NasClient';
import { NasConnectionStore } from './NasConnectionStore';
import { NasSecretStore } from './NasSecretStore';
import { NasStreamSource } from './NasStreamSource';
import { findSavedNasConnection } from './NasStreamRules';
import { DlnaClient } from '../dlna/DlnaClient';
import { isDlnaConnection } from '../dlna/DlnaConnectionRules';

export class NasConnectionSaveResult {
  saved: boolean = false;
  connections: NasConnection[] = [];
  secretSaveFailed: boolean = false;
  changed: boolean = false;
}

export enum NasCloudPullResult {
  SUCCESS = 0,
  DISABLED = 1,
  FAILED = 2
}

const CLOUD_PULL_TIMEOUT_MS: number = 30000;

/** NAS（WebDAV/SMB/DLNA）连接列表与密码的读写；状态由 controller 持有。 */
export class NasConnectionRepository {
  private readonly store: NasConnectionStore = new NasConnectionStore();
  private readonly passwordCache: Map<string, string> = new Map<string, string>();

  load(context: common.UIAbilityContext): NasConnection[] {
    this.store.init(context);
    return this.store.load();
  }

  clearPasswords(): void {
    this.passwordCache.clear();
  }

  async save(context: common.UIAbilityContext | undefined,
    normalized: NasConnection, password: string): Promise<NasConnectionSaveResult> {
    const result: NasConnectionSaveResult = new NasConnectionSaveResult();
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
        await NasSecretStore.save(normalized.id, existingPassword);
      } catch (err) {
        const error: BusinessError = err as BusinessError;
        Logger.warn('Nas', `save secret failed: ${error.code} ${error.message}`);
        result.secretSaveFailed = true;
      }
    }
    result.changed = this.store.upsert(normalized);
    this.requestCloudSync(context);
    result.saved = true;
    result.connections = this.store.load();
    return result;
  }

  removeConnections(context: common.UIAbilityContext | undefined,
    connection: NasConnection): NasConnection[] {
    if (context !== undefined) {
      this.store.init(context);
    }
    if (this.store.available()) {
      this.store.markDeleted(connection);
    }
    this.passwordCache.delete(connection.id);
    smbHttpBridge.releaseConnection(connection.id);
    this.requestCloudSync(context);
    return this.store.load();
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
  async pullFromCloud(context: common.UIAbilityContext | undefined): Promise<NasCloudPullResult> {
    if (context === undefined) {
      return NasCloudPullResult.FAILED;
    }
    if (!cloudTableSyncService.isEnabled()) {
      return NasCloudPullResult.DISABLED;
    }
    try {
      await cloudTableSyncService.init(context);
      if (!cloudTableSyncService.hasNasConnectionTable()) {
        return NasCloudPullResult.FAILED;
      }
      const ok: boolean = await cloudTableSyncService.syncTablesNowAndWait(
        context,
        [TABLE_NAS_CONNECTIONS],
        CLOUD_PULL_TIMEOUT_MS,
        relationalStore.SyncMode.SYNC_MODE_CLOUD_FIRST
      );
      return ok ? NasCloudPullResult.SUCCESS : NasCloudPullResult.FAILED;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Nas', `pull connections from cloud failed: ${err.code} ${err.message}`);
      return NasCloudPullResult.FAILED;
    }
  }

  private requestCloudSync(context: common.UIAbilityContext | undefined): void {
    if (context === undefined) {
      return;
    }
    // 不在调用前检查 hasNasConnectionTable：syncNow 会先初始化并注册 NAS 表，
    // 避免冷启动/首次改动时因尚未注册而静默跳过同步。
    cloudTableSyncService.syncNow(context, relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST,
      [TABLE_NAS_CONNECTIONS]).catch((err: BusinessError) => {
      Logger.warn('Nas', `sync connections failed: ${err.code} ${err.message}`);
    });
  }

  async removeSecret(connectionId: string): Promise<void> {
    await NasSecretStore.remove(connectionId);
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
      const password: string = await NasSecretStore.load(connectionId);
      this.passwordCache.set(connectionId, password);
      return password;
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      Logger.warn('Nas', `load secret failed: ${error.code} ${error.message}`);
      return '';
    }
  }

  async streamSource(connection: NasConnection, remotePath: string): Promise<NasStreamSource> {
    if (isSmbConnection(connection)) {
      const password: string = await this.passwordFor(connection.id);
      return await smbHttpBridge.registerStream(connection, password, remotePath);
    }
    if (isDlnaConnection(connection)) {
      const dlnaClient: DlnaClient = new DlnaClient(connection);
      try {
        return await dlnaClient.streamSource(remotePath);
      } finally {
        dlnaClient.close();
      }
    }
    const password: string = await this.passwordFor(connection.id);
    const client: NasClient = new NasClient(connection, password);
    return client.streamSource(remotePath);
  }

  /** 解析任意已保存连接的在线播放地址；不要求当前正在浏览该连接。 */
  async streamSourceFor(connections: NasConnection[], connectionId: string,
    remotePath: string): Promise<NasStreamSource | undefined> {
    const connection: NasConnection | undefined = findSavedNasConnection(connectionId, connections);
    if (connection === undefined) {
      return undefined;
    }
    return this.streamSource(connection, remotePath);
  }
}
