import { connection } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from './Logger';

/** 网络状态判断：Wi-Fi / 非 Wi-Fi（上传前 Wi-Fi 检查、NAS 在线播放流量提示）。 */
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

  /** 已连接且默认网络不是 Wi-Fi（蜂窝/以太网等）；无网络或查询失败返回 false。 */
  static async isNonWifiConnected(): Promise<boolean> {
    try {
      const handle: connection.NetHandle = await connection.getDefaultNet();
      if (handle === undefined || handle.netId === 0) {
        return false;
      }
      const capabilities: connection.NetCapabilities = await connection.getNetCapabilities(handle);
      const bearers: connection.NetBearType[] = capabilities.bearerTypes;
      if (bearers === undefined || bearers.length === 0) {
        return false;
      }
      return bearers.indexOf(connection.NetBearType.BEARER_WIFI) < 0;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Network', `check non-wifi failed: ${err.code} ${err.message}`);
      return false;
    }
  }
}
