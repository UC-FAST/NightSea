import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';

export function closeResultSet(resultSet: relationalStore.ResultSet | undefined,
  tag: string = 'Cache', detail: boolean = false): void {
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

export function safeRollback(store: relationalStore.RdbStore, tag: string = 'Cache'): void {
  try {
    store.rollBack();
  } catch (error) {
    Logger.warn(tag, 'RDB rollback failed');
  }
}
