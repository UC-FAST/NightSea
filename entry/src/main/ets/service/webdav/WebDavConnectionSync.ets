import { relationalStore } from '@kit.ArkData';
import { WebDavConnection } from '../../model/WebDavConnection';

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
    'protocolConfig': connection.protocolConfig
  };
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
    left.protocolConfig === right.protocolConfig;
}
