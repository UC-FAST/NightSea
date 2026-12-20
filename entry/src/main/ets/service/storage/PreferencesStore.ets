import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';

/**
 * 类型化 Preferences 访问。
 * 所有 Repository 共用同一个实例，避免各自持有 prefs 并重复 try/catch。
 */
export class PreferencesStore {
  private prefs: preferences.Preferences | undefined = undefined;

  setPreferences(prefs: preferences.Preferences | undefined): void {
    this.prefs = prefs;
  }

  available(): boolean {
    return this.prefs !== undefined;
  }

  get(key: string, defValue: preferences.ValueType): preferences.ValueType {
    const prefs: preferences.Preferences | undefined = this.prefs;
    if (prefs === undefined) {
      return defValue;
    }
    try {
      return prefs.getSync(key, defValue);
    } catch (err) {
      Logger.warn('Storage', `preferences read failed: ${(err as BusinessError).message}`);
      return defValue;
    }
  }

  put(key: string, value: preferences.ValueType): void {
    const prefs: preferences.Preferences | undefined = this.prefs;
    if (prefs === undefined) {
      return;
    }
    try {
      prefs.putSync(key, value);
      prefs.flush().catch((err: BusinessError) => {
        Logger.warn('Storage', `preferences flush failed: ${err.message}`);
      });
    } catch (err) {
      Logger.warn('Storage', `preferences write failed: ${(err as BusinessError).message}`);
    }
  }

  /** 关键状态写入后同步落盘，缩小进程被强杀时的丢失窗口；仅用于小体量键。 */
  putAndFlush(key: string, value: preferences.ValueType): void {
    const prefs: preferences.Preferences | undefined = this.prefs;
    if (prefs === undefined) {
      return;
    }
    try {
      prefs.putSync(key, value);
      prefs.flushSync();
    } catch (err) {
      Logger.warn('Storage', `preferences putAndFlush failed: ${(err as BusinessError).message}`);
    }
  }

  /** 损坏数据只备份一次，避免后续启动把原始内容覆盖掉。 */
  backupCorruptValue(key: string, raw: string): void {
    if (raw.length === 0) {
      return;
    }
    if (this.get(`${key}Backup`, '') !== '') {
      return;
    }
    this.put(`${key}Backup`, raw);
    Logger.warn('Storage', `backed up corrupt ${key}`);
  }
}
