import { connection } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from './Logger';

/** 网络状态判断：仅用于上传前的 Wi-Fi 检查。 */
export class NetworkState {
  static async isWifi(): Promise<boolean> {
    try {
      const handle: connection.NetHandle = await connection.getDefaultNet();
      if (handle === undefined || handle.netId === 0) {
        return false;
      }
      const capabilities: connection.NetCapabilities = await connection.getNetCapabilities(handle);
      const bearers: connection.NetBearType[] = capabilities.bearerTypes;
      return bearers !== undefined && bearers.indexOf(connection.NetBearType.BEARER_WIFI) >= 0;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Network', `check wifi failed: ${err.code} ${err.message}`);
      return false;
    }
  }
}
