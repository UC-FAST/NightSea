export interface SmbNativeEntry {
  name: string;
  isDirectory: boolean;
  size: number;
  modifiedAtSec: number;
}

export interface SmbNativeStat {
  isDirectory: boolean;
  size: number;
  modifiedAtSec: number;
}

export interface SmbOpenFileResult {
  fileHandle: number;
  size: number;
}

export function connect(
  host: string,
  port: number,
  username: string,
  password: string,
  share: string,
  basePath: string,
  timeoutSec: number
): Promise<number>;

export function stat(handle: number, path: string): Promise<SmbNativeStat>;

export function list(handle: number, path: string): Promise<SmbNativeEntry[]>;

export function openRead(handle: number, path: string): Promise<SmbOpenFileResult>;

export function read(fileHandle: number, offset: number, length: number): Promise<ArrayBuffer>;

export function openWrite(handle: number, path: string): Promise<number>;

export function write(fileHandle: number, offset: number, data: ArrayBuffer): Promise<number>;

export function closeFile(fileHandle: number): Promise<void>;

export function mkdir(handle: number, path: string): Promise<boolean>;

export function rename(handle: number, sourcePath: string, destinationPath: string): Promise<void>;

export function unlink(handle: number, path: string): Promise<void>;

export function close(handle: number): Promise<void>;
