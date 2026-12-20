import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { isSmbAbiSupported } from '../../common/SmbRules';
import { NasError, NasErrorKind } from '../../model/NasConnection';
import type { SmbNativeEntry, SmbOpenFileResult } from 'libnightsea_smb.so';

const SMB_NATIVE_MODULE_NAME: string = 'libnightsea_smb.so';

export interface SmbNativeModule {
  connect(host: string, port: number, username: string, password: string, share: string,
    basePath: string, timeoutSec: number): Promise<number>;
  list(handle: number, path: string): Promise<SmbNativeEntry[]>;
  openRead(handle: number, path: string): Promise<SmbOpenFileResult>;
  read(fileHandle: number, offset: number, length: number): Promise<ArrayBuffer>;
  openWrite(handle: number, path: string): Promise<number>;
  write(fileHandle: number, offset: number, data: ArrayBuffer): Promise<number>;
  closeFile(fileHandle: number): Promise<void>;
  mkdir(handle: number, path: string): Promise<boolean>;
  rename(handle: number, sourcePath: string, destinationPath: string): Promise<void>;
  unlink(handle: number, path: string): Promise<void>;
  close(handle: number): Promise<void>;
}

let cachedNative: SmbNativeModule | undefined = undefined;

/** 当前设备是否具备受支持的原生库运行环境（arm64-v8a 真机或 x86_64 模拟器）；其他 ABI 禁用 SMB 且不加载 .so。 */
export function isSmbRuntimeSupported(): boolean {
  return isSmbAbiSupported(deviceInfo.abiList);
}

/** 按需加载 libnightsea_smb.so（仅 UI 主线程调用）；不支持的环境直接抛 SMB_RUNTIME_UNSUPPORTED，不触发动态库加载。 */
export function loadSmbNative(): SmbNativeModule {
  if (cachedNative !== undefined) {
    return cachedNative;
  }
  if (!isSmbRuntimeSupported()) {
    throw new NasError(NasErrorKind.SMB_RUNTIME_UNSUPPORTED, 'smb native unavailable in this environment');
  }
  try {
    const native: SmbNativeModule = loadNativeModule(SMB_NATIVE_MODULE_NAME) as SmbNativeModule;
    cachedNative = native;
    return native;
  } catch (error) {
    const err = error as BusinessError;
    Logger.warn('Smb', `load native module failed: ${err.code} ${err.message}`);
    throw new NasError(NasErrorKind.SMB_RUNTIME_UNSUPPORTED, 'load smb native module failed');
  }
}
