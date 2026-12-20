import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';

export function closeResultSet(resultSet: relationalStore.ResultSet | undefined,
  tag: string = 'Storage', detail: boolean = false): void {
  if (resultSet === undefined) {
    return;
  }
  try {
    resultSet.close();
  } catch (error) {
    if (detail) {
      const err = error as BusinessError;
      Logger.warn(tag, `close result set failed: ${err.code} ${err.message}`);
      return;
    }
    Logger.warn(tag, 'close result set failed');
  }
}

export function safeRollback(store: relationalStore.RdbStore, tag: string = 'Storage'): void {
  try {
    store.rollBack();
  } catch (error) {
    Logger.warn(tag, 'RDB rollback failed');
  }
}

/** 单行更新：主键 + 待写入列。 */
export class RdbRowUpdate {
  id: string = '';
  values: relationalStore.ValuesBucket = {};
}

/** 同步事务包装：失败时回滚并记录日志。 */
export function runInTransaction(store: relationalStore.RdbStore, action: () => void,
  tag: string = 'Storage', detail: string = 'transaction failed'): boolean {
  try {
    store.beginTransaction();
    action();
    store.commit();
    return true;
  } catch (error) {
    safeRollback(store, tag);
    const err = error as BusinessError;
    Logger.warn(tag, `${detail}: ${err.code} ${err.message}`);
    return false;
  }
}

/** 按主键批量更新同一张表；任何一行失败都会回滚。 */
export function updateRowsById(store: relationalStore.RdbStore, table: string, idField: string,
  updates: RdbRowUpdate[], tag: string = 'Storage'): boolean {
  if (updates.length === 0) {
    return true;
  }
  return runInTransaction(store, (): void => {
    for (let i = 0; i < updates.length; i++) {
      const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(table);
      predicates.equalTo(idField, updates[i].id);
      store.updateSync(updates[i].values, predicates);
    }
  }, tag, `update ${table} rows failed`);
}
