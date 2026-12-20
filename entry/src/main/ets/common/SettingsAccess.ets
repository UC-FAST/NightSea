import { PreferenceAccess } from './PreferenceAccess';

/** 通用设置读写（Preferences 键值）；由 LibraryStorageService 实现。 */
export interface SettingsAccess extends PreferenceAccess {
  getString(key: string, defValue: string): string;
  getBoolean(key: string, defValue: boolean): boolean;
  putString(key: string, value: string): void;
  putBoolean(key: string, value: boolean): void;
}
