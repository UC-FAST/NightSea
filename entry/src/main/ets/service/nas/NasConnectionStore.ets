import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { generateUuid } from '../../common/IdUtil';
import { runInTransaction } from '../RdbUtils';
import {
  isValidNasConnection,
  normalizeNasConnection,
  NasConnection
} from '../../model/NasConnection';
import { nightSeaDatabase } from '../NightSeaDatabase';
import { TABLE_NAS_CONNECTIONS } from '../cloud/CloudTableDefinitions';
import {
  buildDeletedConnection, connectionRowValues, sameConnectionContent
} from './NasConnectionSync';

// password 是云表预留列，本地不回读，避免把任何密码带入连接对象。
const SELECT_CONNECTIONS_SQL: string =
  'SELECT id,name,protocol,host,port,rootPath,username,useTls,allowSelfSigned,hasPassword,protocolConfig,deleted ' +
    'FROM nasconnections';

/** NAS（WebDAV/SMB/DLNA）连接元数据；存于 nightsea.db，密码单独由 NasSecretStore 保存。 */
export class NasConnectionStore {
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

  load(): NasConnection[] {
    const store: relationalStore.RdbStore | undefined = this.store;
    if (store === undefined) {
      return [];
    }
    const result: NasConnection[] = [];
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
      const deletedIndex: number = resultSet.getColumnIndex('deleted');
      while (resultSet.goToNextRow()) {
        const raw: NasConnection = new NasConnection();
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
        raw.deleted = resultSet.getLong(deletedIndex) !== 0;
        if (raw.deleted) {
          continue;
        }
        const connection: NasConnection = normalizeNasConnection(raw);
        if (connection.id.length === 0 || !isValidNasConnection(connection)) {
          continue;
        }
        result.push(connection);
      }
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      Logger.warn('Nas', `load connections failed: ${error.code} ${error.message}`);
      return [];
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) {
          Logger.warn('Nas', 'close result set failed');
        }
      }
    }
    result.sort((a: NasConnection, b: NasConnection): number => a.name.localeCompare(b.name));
    return result;
  }

  /** 单行写入连接；返回是否实际发生新增/修改，供角标标脏判定。 */
  upsert(connection: NasConnection): boolean {
    const store: relationalStore.RdbStore | undefined = this.store;
    if (store === undefined || connection.id.length === 0) {
      return false;
    }
    const current: NasConnection[] = this.load();
    let previous: NasConnection | undefined = undefined;
    for (let i = 0; i < current.length; i++) {
      if (current[i].id === connection.id) {
        previous = current[i];
        break;
      }
    }
    if (previous !== undefined && sameConnectionContent(previous, connection)) {
      return false;
    }
    try {
      store.insertSync(TABLE_NAS_CONNECTIONS, connectionRowValues(connection, Date.now()),
        relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      return true;
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      Logger.warn('Nas', `save connection failed: ${error.code} ${error.message}`);
      return false;
    }
  }

  /** 写入 deleted=1 墓碑行；不物理删除，保证删除能作为普通更新同步到其他设备。 */
  markDeleted(connection: NasConnection): boolean {
    const store: relationalStore.RdbStore | undefined = this.store;
    if (store === undefined || connection.id.length === 0) {
      return false;
    }
    const tombstone: NasConnection = buildDeletedConnection(connection);
    try {
      store.insertSync(TABLE_NAS_CONNECTIONS, connectionRowValues(tombstone, Date.now()),
        relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      return true;
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      Logger.warn('Nas', `delete connection failed: ${error.code} ${error.message}`);
      return false;
    }
  }

  /** 强制重写全部本机 NAS 连接行，刷新 updatedAt 以触发云端上传。 */
  forceUpload(connections: NasConnection[]): number {
    const store: relationalStore.RdbStore | undefined = this.store;
    if (store === undefined) {
      return -1;
    }
    if (connections.length === 0) {
      return 0;
    }
    const now: number = Date.now();
    const ok: boolean = runInTransaction(store, (): void => {
      for (let i = 0; i < connections.length; i++) {
        const connection: NasConnection = connections[i];
        store.insertSync(TABLE_NAS_CONNECTIONS, connectionRowValues(connection, now),
          relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      }
    }, 'Nas', 'force upload connections failed');
    if (!ok) {
      return -1;
    }
    Logger.info('Nas', `connections forced for upload: ${connections.length}`);
    return connections.length;
  }

  generateId(): string {
    return generateUuid();
  }
}
