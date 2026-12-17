import { relationalStore } from '@kit.ArkData';
import { PROTOCOL_DELETED, WebDavConnection } from '../../model/WebDavConnection';

/**
 * 连接元数据写入云同步表的行值。
 * nasconnections.password 仅为预留列：这里刻意不写 password，云端行保持 NULL；
 * hasPassword 只同步“是否存在密码”的标记，密码内容仍只保存在本机
 * WebDavSecretStore（AssetStore），不上传、不参与同步。
 */
export function connectionRowValues(connection: WebDavConnection,
  updatedAt: number): relationalStore.ValuesBucket {
  return {
    'id': connection.id,
    'name': connection.name,
    'protocol': connection.protocol,
    'host': connection.host,
    'port': connection.port,
    'rootPath': connection.rootPath,
    'username': connection.username,
    'useTls': connection.useTls ? 1 : 0,
    'allowSelfSigned': connection.allowSelfSigned ? 1 : 0,
    'hasPassword': connection.hasPassword ? 1 : 0,
    'updatedAt': updatedAt,
    'protocolConfig': connection.protocolConfig,
    'deleted': connection.deleted ? 1 : 0
  };
}

/** 构造软删除墓碑行：清空业务字段并清空 host，旧版本也会按无效连接跳过。 */
export function buildDeletedConnection(connection: WebDavConnection): WebDavConnection {
  const tombstone: WebDavConnection = new WebDavConnection();
  tombstone.id = connection.id;
  tombstone.name = '';
  tombstone.protocol = PROTOCOL_DELETED;
  tombstone.host = '';
  tombstone.port = 0;
  tombstone.rootPath = '/';
  tombstone.username = '';
  tombstone.useTls = false;
  tombstone.allowSelfSigned = false;
  tombstone.hasPassword = false;
  tombstone.protocolConfig = '{}';
  tombstone.deleted = true;
  return tombstone;
}

/** 比较连接内容；id 用于定位行，不参与内容变化判断。 */
export function sameConnectionContent(left: WebDavConnection, right: WebDavConnection): boolean {
  return left.name === right.name &&
    left.protocol === right.protocol &&
    left.host === right.host &&
    left.port === right.port &&
    left.rootPath === right.rootPath &&
    left.username === right.username &&
    left.useTls === right.useTls &&
    left.allowSelfSigned === right.allowSelfSigned &&
    left.hasPassword === right.hasPassword &&
    left.protocolConfig === right.protocolConfig &&
    left.deleted === right.deleted;
}
