import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { Logger } from '../../common/Logger';
import {
  isValidWebDavConnection,
  normalizeWebDavConnection,
  WebDavConnection
} from '../../model/WebDavConnection';
import { nightSeaDatabase } from '../NightSeaDatabase';
import { TABLE_NAS_CONNECTIONS } from '../cloud/CloudTableDefinitions';
import { connectionRowValues, sameConnectionContent } from './WebDavConnectionSync';

// password 是云表预留列，本地不回读，避免把任何密码带入连接对象。
const SELECT_CONNECTIONS_SQL: string =
  'SELECT id,name,protocol,host,port,rootPath,username,useTls,allowSelfSigned,hasPassword,protocolConfig ' +
    'FROM nasconnections';

/** WebDAV 连接元数据；存于 nightsea.db，密码单独由 WebDavSecretStore 保存。 */
export class WebDavConnectionStore {
  private store: relationalStore.RdbStore | undefined = undefined;

  init(context: common.UIAbilityContext): void {
    if (this.store !== undefined) {
      return;
    }
    if (!nightSeaDatabase.init(context)) {
      this.store = undefined;
      return;
    }
    this.store = nightSeaDatabase.getStore();
  }

  available(): boolean {
    return this.store !== undefined;
  }

  load(): WebDavConnection[] {
    const store: relationalStore.RdbStore | undefined = this.store;
    if (store === undefined) {
      return [];
    }
    const result: WebDavConnection[] = [];
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync(SELECT_CONNECTIONS_SQL);
      const idIndex: number = resultSet.getColumnIndex('id');
      const nameIndex: number = resultSet.getColumnIndex('name');
      const protocolIndex: number = resultSet.getColumnIndex('protocol');
      const hostIndex: number = resultSet.getColumnIndex('host');
      const portIndex: number = resultSet.getColumnIndex('port');
      const rootPathIndex: number = resultSet.getColumnIndex('rootPath');
      const usernameIndex: number = resultSet.getColumnIndex('username');
      const useTlsIndex: number = resultSet.getColumnIndex('useTls');
      const selfSignedIndex: number = resultSet.getColumnIndex('allowSelfSigned');
      const hasPasswordIndex: number = resultSet.getColumnIndex('hasPassword');
      const protocolConfigIndex: number = resultSet.getColumnIndex('protocolConfig');
      while (resultSet.goToNextRow()) {
        const raw: WebDavConnection = new WebDavConnection();
        raw.id = resultSet.getString(idIndex);
        raw.name = resultSet.getString(nameIndex);
        raw.protocol = resultSet.getString(protocolIndex);
        raw.host = resultSet.getString(hostIndex);
        raw.port = resultSet.getLong(portIndex);
        raw.rootPath = resultSet.getString(rootPathIndex);
        raw.username = resultSet.getString(usernameIndex);
        raw.useTls = resultSet.getLong(useTlsIndex) !== 0;
        raw.allowSelfSigned = resultSet.getLong(selfSignedIndex) !== 0;
        raw.hasPassword = resultSet.getLong(hasPasswordIndex) !== 0;
        raw.protocolConfig = resultSet.getString(protocolConfigIndex);
        const connection: WebDavConnection = normalizeWebDavConnection(raw);
        if (connection.id.length === 0 || !isValidWebDavConnection(connection)) {
          continue;
        }
        result.push(connection);
      }
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      Logger.warn('WebDav', `load connections failed: ${error.code} ${error.message}`);
      return [];
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (err) { // silent-ok: 关闭连接查询结果失败不影响返回
        }
      }
    }
    result.sort((a: WebDavConnection, b: WebDavConnection): number => a.name.localeCompare(b.name));
    return result;
  }

  /** 写入连接行；返回是否实际发生新增/修改/删除，供角标标脏判定。 */
  save(connections: WebDavConnection[]): boolean {
    const store: relationalStore.RdbStore | undefined = this.store;
    if (store === undefined) {
      return false;
    }
    const existing: Map<string, WebDavConnection> = new Map<string, WebDavConnection>();
    const current: WebDavConnection[] = this.load();
    for (let i = 0; i < current.length; i++) {
      existing.set(current[i].id, current[i]);
    }
    const nextIds: Set<string> = new Set<string>();
    let changed: boolean = false;
    try {
      for (let i = 0; i < connections.length; i++) {
        const connection: WebDavConnection = connections[i];
        if (connection.id.length === 0) {
          continue;
        }
        nextIds.add(connection.id);
        const previous: WebDavConnection | undefined = existing.get(connection.id);
        if (previous !== undefined && sameConnectionContent(previous, connection)) {
          continue;
        }
        store.insertSync(TABLE_NAS_CONNECTIONS, connectionRowValues(connection, Date.now()),
          relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
        changed = true;
      }
      existing.forEach((_connection: WebDavConnection, id: string) => {
        if (nextIds.has(id)) {
          return;
        }
        const predicates: relationalStore.RdbPredicates =
          new relationalStore.RdbPredicates(TABLE_NAS_CONNECTIONS);
        predicates.equalTo('id', id);
        store.deleteSync(predicates);
        changed = true;
      });
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      Logger.warn('WebDav', `save connections failed: ${error.code} ${error.message}`);
    }
    return changed;
  }

  /** 强制重写全部本机 NAS 连接行，刷新 updatedAt 以触发云端上传。 */
  forceUpload(connections: WebDavConnection[]): number {
    const store: relationalStore.RdbStore | undefined = this.store;
    if (store === undefined) {
      return -1;
    }
    if (connections.length === 0) {
      return 0;
    }
    const now: number = Date.now();
    try {
      store.beginTransaction();
      for (let i = 0; i < connections.length; i++) {
        const connection: WebDavConnection = connections[i];
        const predicates: relationalStore.RdbPredicates =
          new relationalStore.RdbPredicates(TABLE_NAS_CONNECTIONS);
        predicates.equalTo('id', connection.id);
        store.deleteSync(predicates);
        store.insertSync(TABLE_NAS_CONNECTIONS, connectionRowValues(connection, now),
          relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      }
      store.commit();
      Logger.info('WebDav', `connections forced for upload: ${connections.length}`);
      return connections.length;
    } catch (error) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        Logger.warn('WebDav', 'force upload connections rollback failed');
      }
      const err: BusinessError = error as BusinessError;
      Logger.warn('WebDav', `force upload connections failed: ${err.code} ${err.message}`);
      return -1;
    }
  }

  generateId(): string {
    return util.generateRandomUUID();
  }
}
