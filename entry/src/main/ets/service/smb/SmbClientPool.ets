import { NasConnection } from '../../model/NasConnection';
import { SmbClient } from './SmbClient';

const SMB_POOL_MAX_IDLE_PER_CONNECTION: number = 2;
const SMB_POOL_IDLE_TTL_MS: number = 120 * 1000;

export class SmbPooledClient {
  client: SmbClient;
  connectionId: string = '';
  host: string = '';
  port: number = 0;
  username: string = '';
  rootPath: string = '';
  password: string = '';
  idleSinceMs: number = 0;

  constructor(client: SmbClient, connection: NasConnection, password: string) {
    this.client = client;
    this.connectionId = connection.id;
    this.host = connection.host;
    this.port = connection.port;
    this.username = connection.username;
    this.rootPath = connection.rootPath;
    this.password = password;
  }

  matches(connection: NasConnection, password: string): boolean {
    return this.connectionId === connection.id && this.host === connection.host &&
      this.port === connection.port && this.username === connection.username &&
      this.rootPath === connection.rootPath && this.password === password;
  }
}

export class SmbClientPool {
  private idle: Map<string, SmbPooledClient[]> = new Map<string, SmbPooledClient[]>();
  private blocked: Set<string> = new Set<string>();

  async acquire(connection: NasConnection, password: string): Promise<SmbPooledClient> {
    this.pruneIdle(Date.now());
    this.blocked.delete(connection.id);
    const list: SmbPooledClient[] | undefined = this.idle.get(connection.id);
    let reused: SmbPooledClient | undefined = undefined;
    if (list !== undefined) {
      while (list.length > 0) {
        const candidate: SmbPooledClient | undefined = list.pop();
        if (candidate === undefined) {
          break;
        }
        if (candidate.matches(connection, password) && !candidate.client.isClosed()) {
          reused = candidate;
          break;
        }
        candidate.client.close();
      }
      if (list.length === 0) {
        this.idle.delete(connection.id);
      }
    }
    if (reused !== undefined) {
      return reused;
    }
    const client: SmbClient = new SmbClient(connection, password);
    await client.connect();
    return new SmbPooledClient(client, connection, password);
  }

  release(entry: SmbPooledClient): void {
    if (entry.client.isClosed() || this.blocked.has(entry.connectionId)) {
      entry.client.close();
      return;
    }
    this.pruneIdle(Date.now());
    let list: SmbPooledClient[] | undefined = this.idle.get(entry.connectionId);
    if (list === undefined) {
      list = [];
      this.idle.set(entry.connectionId, list);
    }
    if (list.length >= SMB_POOL_MAX_IDLE_PER_CONNECTION) {
      entry.client.close();
      return;
    }
    entry.idleSinceMs = Date.now();
    list.push(entry);
  }

  discard(entry: SmbPooledClient): void {
    if (!entry.client.isClosed()) {
      entry.client.close();
    }
  }

  clearConnection(connectionId: string): void {
    this.blocked.add(connectionId);
    const list: SmbPooledClient[] | undefined = this.idle.get(connectionId);
    this.idle.delete(connectionId);
    if (list === undefined) {
      return;
    }
    for (let i = 0; i < list.length; i++) {
      list[i].client.close();
    }
  }

  pruneIdle(now: number): void {
    const expiredKeys: string[] = [];
    this.idle.forEach((list: SmbPooledClient[], key: string): void => {
      let writeIndex: number = 0;
      for (let i = 0; i < list.length; i++) {
        const entry: SmbPooledClient = list[i];
        if (entry.client.isClosed() || now - entry.idleSinceMs > SMB_POOL_IDLE_TTL_MS) {
          entry.client.close();
          continue;
        }
        list[writeIndex] = entry;
        writeIndex++;
      }
      list.length = writeIndex;
      if (list.length === 0) {
        expiredKeys.push(key);
      }
    });
    for (let i = 0; i < expiredKeys.length; i++) {
      this.idle.delete(expiredKeys[i]);
    }
  }
}
