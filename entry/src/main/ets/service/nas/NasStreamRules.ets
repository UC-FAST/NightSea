import { isSelfSignedTlsConnection, NasConnection } from '../../model/NasConnection';
import { isSmbConnection } from '../../common/SmbRules';
import { findNasConnection } from './NasImportRules';

const NO_RETIRED_CONNECTIONS: Map<string, NasConnection> = new Map<string, NasConnection>();

/** 在线播放地址只从当前已保存的连接解析；本次运行删除过的连接不参与。 */
export function findSavedNasConnection(connectionId: string,
  connections: NasConnection[]): NasConnection | undefined {
  return findNasConnection(connectionId, connections, NO_RETIRED_CONNECTIONS);
}

/** 连接是否为自签名 HTTPS（含本次运行删除过的连接）；找不到连接时视为否。 */
export function isSelfSignedTlsFor(connectionId: string, connections: NasConnection[],
  retiredConnections: Map<string, NasConnection>): boolean {
  const connection: NasConnection | undefined =
    findNasConnection(connectionId, connections, retiredConnections);
  return connection !== undefined && isSelfSignedTlsConnection(connection);
}

/** 连接是否为 SMB（含本次运行删除过的连接）；找不到连接时视为否。 */
export function isSmbConnectionFor(connectionId: string, connections: NasConnection[],
  retiredConnections: Map<string, NasConnection>): boolean {
  const connection: NasConnection | undefined =
    findNasConnection(connectionId, connections, retiredConnections);
  return connection !== undefined && isSmbConnection(connection);
}
