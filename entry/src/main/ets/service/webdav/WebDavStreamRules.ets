import { isSelfSignedTlsConnection, WebDavConnection } from '../../model/WebDavConnection';
import { findWebDavConnection } from './WebDavImportRules';

/** 在线播放地址只从当前已保存的连接解析；本次运行删除过的连接不参与。 */
export function findSavedWebDavConnection(connectionId: string,
  connections: WebDavConnection[]): WebDavConnection | undefined {
  for (let i = 0; i < connections.length; i++) {
    if (connections[i].id === connectionId) {
      return connections[i];
    }
  }
  return undefined;
}

/** 连接是否为自签名 HTTPS（含本次运行删除过的连接）；找不到连接时视为否。 */
export function isSelfSignedTlsFor(connectionId: string, connections: WebDavConnection[],
  retiredConnections: Map<string, WebDavConnection>): boolean {
  const connection: WebDavConnection | undefined =
    findWebDavConnection(connectionId, connections, retiredConnections);
  return connection !== undefined && isSelfSignedTlsConnection(connection);
}
