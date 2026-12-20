/** 运行期临时目录名：新目录 remote/remote-tab。 */
export const REMOTE_TEMP_DIR_NAME: string = 'remote';
export const REMOTE_TAB_TEMP_DIR_NAME: string = 'remote-tab';
/** 版本兼容保留（后续删除）：旧目录 webdav/webdav-tab，仅作读取回退与清理。 */
export const LEGACY_TEMP_DIR_NAME: string = 'webdav';
export const LEGACY_TAB_TEMP_DIR_NAME: string = 'webdav-tab';

/** 新目录名对应的旧目录名；未知名称返回空串（版本兼容保留，后续删除）。 */
export function legacyTempDirName(tempDirName: string): string {
  if (tempDirName === REMOTE_TEMP_DIR_NAME) {
    return LEGACY_TEMP_DIR_NAME;
  }
  if (tempDirName === REMOTE_TAB_TEMP_DIR_NAME) {
    return LEGACY_TAB_TEMP_DIR_NAME;
  }
  return '';
}

/** AssetStore 密码别名前缀：新 nightsea.remote.。 */
export const REMOTE_SECRET_ALIAS_PREFIX: string = 'nightsea.remote.';
/** 版本兼容保留（后续删除）：旧密码别名前缀 nightsea.webdav.，仅作读取回退与迁移源。 */
export const LEGACY_SECRET_ALIAS_PREFIX: string = 'nightsea.webdav.';

export function remoteSecretAlias(connectionId: string): string {
  return `${REMOTE_SECRET_ALIAS_PREFIX}${connectionId}`;
}

/** 版本兼容保留（后续删除）：旧密码别名文本。 */
export function legacyRemoteSecretAlias(connectionId: string): string {
  return `${LEGACY_SECRET_ALIAS_PREFIX}${connectionId}`;
}

/** 文件夹 Preferences 键：新键写入。 */
export const MUSIC_FOLDER_URIS_KEY: string = 'musicFolderUris';
/** 版本兼容保留（后续删除）：旧文件夹键与更早的单值文件夹键，仅作读取回退。 */
export const LEGACY_FOLDER_URIS_KEY: string = 'folderUris';
export const LEGACY_FOLDER_URI_KEY: string = 'folderUri';
export const MUSIC_FOLDER_AUTO_SYNC_KEYS_KEY: string = 'musicFolderAutoSyncKeys';
/** 版本兼容保留（后续删除）：旧自动同步文件夹键，仅作读取回退。 */
export const LEGACY_AUTO_SYNC_FOLDER_KEYS_KEY: string = 'autoSyncFolderKeys';

/** 双读 Preferences：新值非空优先，否则旧值。 */
export function pickPrefsRawValue(newRaw: string, legacyRaw: string): string {
  return newRaw.length > 0 ? newRaw : legacyRaw;
}
