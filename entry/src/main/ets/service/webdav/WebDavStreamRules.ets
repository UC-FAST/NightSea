import { isSelfSignedTlsConnection, WebDavConnection } from '../../model/WebDavConnection';
import { findWebDavConnection } from './WebDavImportRules';

const NO_RETIRED_CONNECTIONS: Map<string, WebDavConnection> = new Map<string, WebDavConnection>();

/** 在线播放地址只从当前已保存的连接解析；本次运行删除过的连接不参与。 */
export function findSavedWebDavConnection(connectionId: string,
  connections: WebDavConnection[]): WebDavConnection | undefined {
  return findWebDavConnection(connectionId, connections, NO_RETIRED_CONNECTIONS);
}

/** 连接是否为自签名 HTTPS（含本次运行删除过的连接）；找不到连接时视为否。 */
export function isSelfSignedTlsFor(connectionId: string, connections: WebDavConnection[],
  retiredConnections: Map<string, WebDavConnection>): boolean {
  const connection: WebDavConnection | undefined =
    findWebDavConnection(connectionId, connections, retiredConnections);
  return connection !== undefined && isSelfSignedTlsConnection(connection);
}
