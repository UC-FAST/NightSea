import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import {
  AUDIO_SYNC_CONFIG, PLAYLIST_TABLE_VERSION, TABLE_BLOCKED_STATES, TABLE_NAS_CONNECTIONS,
  TABLE_PLAYLIST_MEMBERS, TABLE_SONG_COVERS, TABLE_SONG_FILES, TABLE_SONG_LYRICS
} from './CloudTableDefinitions';
import { CloudTableRegistry } from './CloudTableRegistry';

interface CloudTableSetupDeps {
  getStore: () => relationalStore.RdbStore | undefined;
  getTables: () => string[];
  setTables: (tables: string[]) => void;
  addTable: (table: string) => void;
  getConfig: () => relationalStore.DistributedConfig;
  getPlaylistTableVersion: (context: common.UIAbilityContext) => number;
  setPlaylistTableVersion: (context: common.UIAbilityContext, version: number) => void;
  onRegistered: () => void;
  onCoreRegistered: () => void;
  onRegisterFailed: (message: string) => void;
}

export class CloudTableSetup {
  private deps: CloudTableSetupDeps;
  private playlistSetupDone: boolean = false;
  private songFileSetupDone: boolean = false;
  private blockedSetupDone: boolean = false;
  private coverSetupDone: boolean = false;
  private playlistMemberSetupDone: boolean = false;
  private lyricSetupDone: boolean = false;
  private nasConnectionSetupDone: boolean = false;

  constructor(deps: CloudTableSetupDeps) {
    this.deps = deps;
  }

  async ensurePlaylistSetup(context: common.UIAbilityContext): Promise<boolean> {
    if (this.playlistSetupDone) {
      await this.ensureNasConnectionTable(context);
      return true;
    }
    const store: relationalStore.RdbStore | undefined = this.deps.getStore();
    if (store === undefined) {
      return false;
    }
    const tableVersion: number = this.deps.getPlaylistTableVersion(context);
    try {
      await CloudTableRegistry.ensureCoreTables(store);
    } catch (error) {
      const err = error as BusinessError;
      this.deps.onRegisterFailed(`create sync tables failed: ${err.code}`);
      Logger.warn('CloudSync', `create sync tables failed: ${err.code} ${err.message}`);
      return false;
    }
    if (tableVersion < PLAYLIST_TABLE_VERSION) {
      this.deps.setPlaylistTableVersion(context, PLAYLIST_TABLE_VERSION);
    }
    try {
      const tables: string[] = await CloudTableRegistry.registerCore(store, this.deps.getConfig());
      this.deps.setTables(tables);
      this.deps.onRegistered();
      this.deps.onCoreRegistered();
    } catch (error) {
      const err = error as BusinessError;
      this.deps.onRegisterFailed(`register sync tables failed: ${err.code}`);
      Logger.warn('CloudSync', `register sync tables failed: ${err.code} ${err.message}`);
      return false;
    }
    // 核心表注册成功后才标记完成；失败时下一次 init/启用会重试。
    this.playlistSetupDone = true;
    await this.ensureBlockedStateTable(context);
    await this.ensureCoverTable(context);
    await this.ensurePlaylistMemberTable(context);
    await this.ensureSongFileTable(context);
    await this.ensureLyricTable(context);
    await this.ensureNasConnectionTable(context);
    return true;
  }

  async ensurePlaylistMemberTable(context: common.UIAbilityContext): Promise<boolean> {
    const store: relationalStore.RdbStore | undefined = this.deps.getStore();
    if (store === undefined) {
      return false;
    }
    if (this.playlistMemberSetupDone && this.hasPlaylistMemberTable()) {
      return true;
    }
    try {
      await CloudTableRegistry.registerTable(store, TABLE_PLAYLIST_MEMBERS, this.deps.getConfig());
      this.deps.addTable(TABLE_PLAYLIST_MEMBERS);
      this.playlistMemberSetupDone = true;
      Logger.info('CloudSync', 'playlistmembers cloud table registered');
      return true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `register playlistmembers table failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  hasPlaylistMemberTable(): boolean {
    return CloudTableRegistry.hasTable(this.deps.getTables(), TABLE_PLAYLIST_MEMBERS);
  }

  async ensureCoverTable(context: common.UIAbilityContext): Promise<boolean> {
    const store: relationalStore.RdbStore | undefined = this.deps.getStore();
    if (store === undefined) {
      return false;
    }
    if (this.coverSetupDone && this.hasCoverTable()) {
      return true;
    }
    try {
      await CloudTableRegistry.registerTable(store, TABLE_SONG_COVERS, this.deps.getConfig());
      this.deps.addTable(TABLE_SONG_COVERS);
      this.coverSetupDone = true;
      Logger.info('CloudSync', 'songcovers cloud table registered');
      return true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `register songcovers table failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  hasCoverTable(): boolean {
    return CloudTableRegistry.hasTable(this.deps.getTables(), TABLE_SONG_COVERS);
  }

  async ensureBlockedStateTable(context: common.UIAbilityContext): Promise<boolean> {
    const store: relationalStore.RdbStore | undefined = this.deps.getStore();
    if (store === undefined) {
      return false;
    }
    if (this.blockedSetupDone && this.hasBlockedStateTable()) {
      return true;
    }
    try {
      await CloudTableRegistry.registerTable(store, TABLE_BLOCKED_STATES, this.deps.getConfig());
      this.deps.addTable(TABLE_BLOCKED_STATES);
      this.blockedSetupDone = true;
      Logger.info('CloudSync', 'blockedstates cloud table registered');
      return true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `register blockedstates table failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  hasBlockedStateTable(): boolean {
    return CloudTableRegistry.hasTable(this.deps.getTables(), TABLE_BLOCKED_STATES);
  }

  async ensureSongFileTable(context: common.UIAbilityContext): Promise<boolean> {
    const store: relationalStore.RdbStore | undefined = this.deps.getStore();
    if (store === undefined) {
      return false;
    }
    if (this.songFileSetupDone && this.deps.getTables().indexOf(TABLE_SONG_FILES) >= 0) {
      return true;
    }
    try {
      await CloudTableRegistry.registerTable(store, TABLE_SONG_FILES, AUDIO_SYNC_CONFIG);
      this.deps.addTable(TABLE_SONG_FILES);
      this.songFileSetupDone = true;
      Logger.info('CloudSync', 'songfiles cloud table registered');
      return true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `register songfiles table failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  /** 歌词表走普通端云同步，autoSync 跟随云同步总开关。 */
  async ensureLyricTable(context: common.UIAbilityContext): Promise<boolean> {
    const store: relationalStore.RdbStore | undefined = this.deps.getStore();
    if (store === undefined) {
      return false;
    }
    if (this.lyricSetupDone && this.hasLyricTable()) {
      return true;
    }
    try {
      await CloudTableRegistry.registerTable(store, TABLE_SONG_LYRICS, this.deps.getConfig());
      this.deps.addTable(TABLE_SONG_LYRICS);
      this.lyricSetupDone = true;
      Logger.info('CloudSync', 'songlyrics cloud table registered');
      return true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `register songlyrics table failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  hasLyricTable(): boolean {
    return CloudTableRegistry.hasTable(this.deps.getTables(), TABLE_SONG_LYRICS);
  }

  /** NAS 连接表：只同步连接元数据，密码仍由本机 AssetStore 保存。 */
  async ensureNasConnectionTable(context: common.UIAbilityContext): Promise<boolean> {
    const store: relationalStore.RdbStore | undefined = this.deps.getStore();
    if (store === undefined) {
      return false;
    }
    if (this.nasConnectionSetupDone && this.hasNasConnectionTable()) {
      return true;
    }
    try {
      await CloudTableRegistry.registerTable(store, TABLE_NAS_CONNECTIONS, this.deps.getConfig());
      this.deps.addTable(TABLE_NAS_CONNECTIONS);
      this.nasConnectionSetupDone = true;
      Logger.info('CloudSync', 'nasconnections cloud table registered');
      return true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `register nasconnections table failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  hasNasConnectionTable(): boolean {
    return CloudTableRegistry.hasTable(this.deps.getTables(), TABLE_NAS_CONNECTIONS);
  }
}
