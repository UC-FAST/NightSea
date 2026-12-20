import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { I18n } from '../common/I18n';
import { Logger } from '../common/Logger';
import { fileExists } from '../common/FileUtil';
import {
  LEGACY_AUTO_SYNC_FOLDER_KEYS_KEY, LEGACY_FOLDER_URI_KEY, LEGACY_FOLDER_URIS_KEY,
  LEGACY_TAB_TEMP_DIR_NAME, LEGACY_TEMP_DIR_NAME, MUSIC_FOLDER_AUTO_SYNC_KEYS_KEY,
  MUSIC_FOLDER_URIS_KEY, REMOTE_TAB_TEMP_DIR_NAME, REMOTE_TEMP_DIR_NAME
} from '../common/LocalStorageNamingRules';
import {
  MigrationSummary, MigrationSummaryInput, MigrationSummaryState, summarizeMigrationStatus
} from '../common/MigrationStatusRules';
import { CONTINUE_SCHEMA_VERSION } from '../model/ContinuationSnapshot';
import { LibraryStorageService } from './LibraryStorageService';
import { nightSeaDatabase } from './NightSeaDatabase';
import { LOCAL_SCHEMA_VERSION } from './SchemaVersion';
import { NasSecretStore } from './nas/NasSecretStore';

/** 当前设备迁移状态快照（只读采集结果，-1 表示未知/读取失败）。 */
export class DeviceMigrationStatus {
  localSchemaVersion: number = LOCAL_SCHEMA_VERSION;
  storedSchemaVersion: number = -1;
  legacySongRows: number = -1;
  backupRows: number = -1;
  folderUrisNew: boolean = false;
  folderUrisLegacy: boolean = false;
  folderUriLegacy: boolean = false;
  folderUriCount: number = 0;
  autoSyncKeysNew: boolean = false;
  autoSyncKeysLegacy: boolean = false;
  autoSyncKeyCount: number = 0;
  secretTotal: number = 0;
  secretCurrent: number = 0;
  secretLegacyOnly: number = 0;
  secretNone: number = 0;
  remoteTempExists: boolean = false;
  remoteTabTempExists: boolean = false;
  legacyTempExists: boolean = false;
  legacyTabTempExists: boolean = false;
}

function countJsonStringArray(raw: string): number {
  try {
    const parsed: string[] = JSON.parse(raw) as string[];
    if (!Array.isArray(parsed)) {
      return 0;
    }
    let count: number = 0;
    for (let i = 0; i < parsed.length; i++) {
      if (typeof parsed[i] === 'string' && parsed[i].length > 0) {
        count++;
      }
    }
    return count;
  } catch (err) {
    const error: BusinessError = err as BusinessError;
    Logger.warn('MigrationStatus', `parse prefs array failed: ${error.message}`);
    return 0;
  }
}

async function collectSecretAliasStatus(status: DeviceMigrationStatus,
  connectionIds: string[]): Promise<void> {
  const unique: Set<string> = new Set<string>();
  for (let i = 0; i < connectionIds.length; i++) {
    const id: string = connectionIds[i].trim();
    if (id.length > 0) {
      unique.add(id);
    }
  }
  const ids: string[] = [];
  unique.forEach((id: string) => {
    ids.push(id);
  });
  let current: number = 0;
  let legacyOnly: number = 0;
  let none: number = 0;
  for (let i = 0; i < ids.length; i++) {
    const id: string = ids[i];
    const hasCurrent: boolean | undefined = await NasSecretStore.hasCurrentAlias(id);
    if (hasCurrent === true) {
      current++;
      continue;
    }
    const hasLegacy: boolean | undefined = await NasSecretStore.hasLegacyAlias(id);
    if (hasLegacy === true) {
      legacyOnly++;
    } else {
      none++;
    }
  }
  status.secretTotal = ids.length;
  status.secretCurrent = current;
  status.secretLegacyOnly = legacyOnly;
  status.secretNone = none;
}

/** 只读采集当前设备迁移状态：DB 旧前缀/备份表、文件夹与自动同步 Preferences 键、NAS 密码别名、临时目录。 */
export async function collectDeviceMigrationStatus(context: common.UIAbilityContext,
  connectionIds: string[]): Promise<DeviceMigrationStatus> {
  const status: DeviceMigrationStatus = new DeviceMigrationStatus();
  status.localSchemaVersion = LOCAL_SCHEMA_VERSION;
  status.storedSchemaVersion = nightSeaDatabase.getStoredSchemaVersion();
  status.legacySongRows = nightSeaDatabase.countLegacyRemoteSourceRows();
  status.backupRows = nightSeaDatabase.countRemoteSourceBackupRows();
  const settings: LibraryStorageService = LibraryStorageService.getInstance();
  const folderNewRaw: string = settings.getString(MUSIC_FOLDER_URIS_KEY, '');
  // 版本兼容保留（后续删除）：旧文件夹键与更早单值键仅用于诊断展示。
  const folderLegacyRaw: string = settings.getString(LEGACY_FOLDER_URIS_KEY, '');
  const folderUriRaw: string = settings.getString(LEGACY_FOLDER_URI_KEY, '');
  status.folderUrisNew = folderNewRaw.length > 0;
  status.folderUrisLegacy = folderLegacyRaw.length > 0;
  status.folderUriLegacy = folderUriRaw.length > 0;
  if (status.folderUrisNew) {
    status.folderUriCount = countJsonStringArray(folderNewRaw);
  } else if (status.folderUrisLegacy) {
    status.folderUriCount = countJsonStringArray(folderLegacyRaw);
  } else {
    status.folderUriCount = status.folderUriLegacy ? 1 : 0;
  }
  const autoNewRaw: string = settings.getString(MUSIC_FOLDER_AUTO_SYNC_KEYS_KEY, '');
  // 版本兼容保留（后续删除）：旧自动同步键仅用于诊断展示。
  const autoLegacyRaw: string = settings.getString(LEGACY_AUTO_SYNC_FOLDER_KEYS_KEY, '');
  status.autoSyncKeysNew = autoNewRaw.length > 0;
  status.autoSyncKeysLegacy = autoLegacyRaw.length > 0;
  if (status.autoSyncKeysNew) {
    status.autoSyncKeyCount = countJsonStringArray(autoNewRaw);
  } else if (status.autoSyncKeysLegacy) {
    status.autoSyncKeyCount = countJsonStringArray(autoLegacyRaw);
  }
  await collectSecretAliasStatus(status, connectionIds);
  status.remoteTempExists = fileExists(`${context.cacheDir}/${REMOTE_TEMP_DIR_NAME}`);
  status.remoteTabTempExists = fileExists(`${context.cacheDir}/${REMOTE_TAB_TEMP_DIR_NAME}`);
  // 版本兼容保留（后续删除）：旧临时目录 webdav/webdav-tab 仅用于诊断展示。
  status.legacyTempExists = fileExists(`${context.cacheDir}/${LEGACY_TEMP_DIR_NAME}`);
  status.legacyTabTempExists = fileExists(`${context.cacheDir}/${LEGACY_TAB_TEMP_DIR_NAME}`);
  return status;
}

function presentText(value: boolean): string {
  return I18n.t(value ? 'migration_status_present' : 'migration_status_absent');
}

function countText(value: number): string {
  return value < 0 ? I18n.t('unknown') : String(value);
}

function buildSummaryInput(status: DeviceMigrationStatus): MigrationSummaryInput {
  const input: MigrationSummaryInput = new MigrationSummaryInput();
  input.localSchemaVersion = status.localSchemaVersion;
  input.storedSchemaVersion = status.storedSchemaVersion;
  input.legacySongRows = status.legacySongRows;
  input.backupRows = status.backupRows;
  input.folderUrisNew = status.folderUrisNew;
  input.folderUrisLegacy = status.folderUrisLegacy;
  input.folderUriLegacy = status.folderUriLegacy;
  input.autoSyncKeysNew = status.autoSyncKeysNew;
  input.autoSyncKeysLegacy = status.autoSyncKeysLegacy;
  input.secretLegacyOnly = status.secretLegacyOnly;
  input.legacyTempExists = status.legacyTempExists;
  input.legacyTabTempExists = status.legacyTabTempExists;
  return input;
}

function formatSummaryLines(status: DeviceMigrationStatus, summary: MigrationSummary): string[] {
  const lines: string[] = [];
  if (summary.state === MigrationSummaryState.COMPLETE) {
    lines.push(I18n.t('migration_status_summary_complete'));
    lines.push(I18n.t('migration_status_summary_complete_desc'));
  } else if (summary.state === MigrationSummaryState.PENDING) {
    lines.push(I18n.t('migration_status_summary_pending'));
    const pending: string[] = [];
    if (summary.schemaPending) {
      pending.push(I18n.t('migration_status_pending_schema', String(status.localSchemaVersion),
        countText(status.storedSchemaVersion)));
    }
    if (summary.legacySongRows > 0) {
      pending.push(I18n.t('migration_status_pending_legacy_rows', String(summary.legacySongRows)));
    }
    if (summary.folderPending) {
      pending.push(I18n.t('migration_status_pending_folder'));
    }
    if (summary.autoSyncPending) {
      pending.push(I18n.t('migration_status_pending_auto_sync'));
    }
    if (summary.secretLegacyOnly > 0) {
      pending.push(I18n.t('migration_status_pending_secret', String(summary.secretLegacyOnly)));
    }
    lines.push(I18n.t('migration_status_summary_pending_lead'));
    for (let i = 0; i < pending.length; i++) {
      lines.push(`- ${pending[i]}`);
    }
  } else {
    lines.push(I18n.t('migration_status_summary_unknown'));
  }
  if (summary.state !== MigrationSummaryState.UNKNOWN) {
    if (summary.legacyKeysRetained) {
      lines.push(I18n.t('migration_status_note_legacy_keys'));
    }
    if (summary.legacyCachePresent) {
      lines.push(I18n.t('migration_status_note_legacy_cache'));
    }
  }
  return lines;
}

/** 把迁移状态快照格式化为多行只读对话框文本：结论总结在前，明细在后。 */
export function formatDeviceMigrationStatus(status: DeviceMigrationStatus): string {
  const summary: MigrationSummary = summarizeMigrationStatus(buildSummaryInput(status));
  const lines: string[] = formatSummaryLines(status, summary);
  lines.push('');
  lines.push(I18n.t('migration_status_db_schema', String(status.localSchemaVersion),
    countText(status.storedSchemaVersion)));
  lines.push(I18n.t('migration_status_legacy_rows', countText(status.legacySongRows)));
  lines.push(I18n.t('migration_status_backup_rows', countText(status.backupRows)));
  lines.push(I18n.t('migration_status_folder_new', presentText(status.folderUrisNew),
    String(status.folderUriCount)));
  lines.push(I18n.t('migration_status_folder_legacy', presentText(status.folderUrisLegacy),
    presentText(status.folderUriLegacy)));
  lines.push(I18n.t('migration_status_autosync_new', presentText(status.autoSyncKeysNew),
    String(status.autoSyncKeyCount)));
  lines.push(I18n.t('migration_status_autosync_legacy', presentText(status.autoSyncKeysLegacy)));
  lines.push(I18n.t('migration_status_secret_total', String(status.secretTotal),
    String(status.secretCurrent)));
  lines.push(I18n.t('migration_status_secret_legacy', String(status.secretLegacyOnly),
    String(status.secretNone)));
  lines.push(I18n.t('migration_status_temp_new', presentText(status.remoteTempExists),
    presentText(status.remoteTabTempExists)));
  lines.push(I18n.t('migration_status_temp_legacy', presentText(status.legacyTempExists),
    presentText(status.legacyTabTempExists)));
  lines.push(I18n.t('migration_status_continuation', String(CONTINUE_SCHEMA_VERSION)));
  return lines.join('\n');
}
