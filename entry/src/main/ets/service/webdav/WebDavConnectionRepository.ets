import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { WebDavConnection } from '../../model/WebDavConnection';
import { WebDavClient } from './WebDavClient';
import { WebDavConnectionStore } from './WebDavConnectionStore';
import { WebDavSecretStore } from './WebDavSecretStore';
import { WebDavStreamSource } from './WebDavStreamSource';

export class WebDavConnectionSaveResult {
  saved: boolean = false;
  connections: WebDavConnection[] = [];
  secretSaveFailed: boolean = false;
}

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
    this.store.save(next);
    result.saved = true;
    result.connections = next;
    return result;
  }

  removeConnections(current: WebDavConnection[], connection: WebDavConnection): WebDavConnection[] {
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
    return next;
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
    const password: string = await this.passwordFor(connection.id);
    const client: WebDavClient = new WebDavClient(connection, password);
    return client.streamSource(remotePath);
  }
}
