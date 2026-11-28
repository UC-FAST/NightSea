import { storageStatistics } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from './Logger';

/** 本地数据分区可用空间；查询失败返回 -1，调用方据此跳过空间拦截。 */
export class StorageSpace {
  static async freeBytes(): Promise<number> {
    try {
      return await storageStatistics.getFreeSize();
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Storage', `query free size failed: ${err.code} ${err.message}`);
      return -1;
    }
  }
}
