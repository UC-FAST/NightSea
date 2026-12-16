import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { I18n } from '../../common/I18n';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { noteFailure } from '../../common/SafeTask';
import { SongKey } from '../../common/SongKey';
import { Song } from '../../model/Song';
import { FAVORITE_PLAYLIST_DEFAULT_NAME, FAVORITE_PLAYLIST_ID, Playlist } from '../../model/Playlist';
import { PlaylistMemberRow } from '../../model/PlaylistMemberRow';
import { SongMetaRow } from '../../model/SongMetaRow';
import { CloudSyncPhase } from '../../model/CloudSyncState';
import { SettingsAccess } from '../../common/SettingsAccess';
import { CacheService } from '../../service/CacheService';
import { CacheLifecycleAccess, LibraryStatusAccess } from '../../service/cache/CacheAccess';
import { LibraryLoadStatus } from '../../service/cache/LoadStatus';
import { PlaylistStore } from '../../service/cache/PlaylistStore';
import { cloudSyncService } from '../../service/CloudSyncService';
import { forceUploadTables } from '../../service/cloud/ForceSyncTables';
import { collectAddableSongIds, partitionSongIds, SongIdPartition } from './PlaylistBatchRules';

const PLAYLIST_MEMBER_SEPARATOR: string = '\u001F';

/** 歌单控制器需要宿主提供的观察状态与云端联动口。 */
export interface PlaylistHost {
  getContext: () => common.UIAbilityContext | undefined;
  cloudAccountLoggedIn: () => boolean;
  getSongs: () => Song[];
  getCurrentIndex: () => number;
  getCurrentSong: () => Song | undefined;
  getPlaylists: () => Playlist[];
  setPlaylists: (playlists: Playlist[]) => void;
  getPlaylistVersion: () => number;
  bumpPlaylistVersion: () => void;
  indexOfId: (id: string) => number;
  songById: (id: string) => Song | undefined;
  pushPlaylistToCloud: (playlist: Playlist) => Promise<void>;
  markPlaylistMembershipPending: (playlistId: string) => void;
  removePlaylistFromCloud: (id: string) => Promise<void>;
  localCloudPlaylists: () => Playlist[];
  buildSongMetaRows: () => SongMetaRow[];
  reloadPlaylistsFromCloud: () => Promise<void>;
  forceUploadNasConnections: () => Promise<number>;
  setAudioFavoriteState: (favorite: boolean) => void;
}

/** 歌单 CRUD、成员表、收藏歌单、云端成员推送/合并。 */
export class PlaylistController {
  private playlists: PlaylistStore;
  private status: LibraryStatusAccess;
  private settings: SettingsAccess;
  private lifecycle: CacheLifecycleAccess;
  private host: PlaylistHost;
  private playlistMembers: Map<string, PlaylistMemberRow> = new Map<string, PlaylistMemberRow>();
  private playlistIndex: Map<string, Playlist> = new Map<string, Playlist>();
  private playlistCacheSource: Playlist[] | undefined = undefined;
  private playlistVersionAtCache: number = -1;

  constructor(playlists: PlaylistStore, status: LibraryStatusAccess, settings: SettingsAccess,
    lifecycle: CacheLifecycleAccess, host: PlaylistHost) {
    this.playlists = playlists;
    this.status = status;
    this.settings = settings;
    this.lifecycle = lifecycle;
    this.host = host;
  }

  loadPlaylistMemberships(): void {
    const loaded: PlaylistMemberRow[] = this.playlists.loadPlaylistMemberships();
    const status: LibraryLoadStatus = this.status.getLoadStatus();
    if (status.membershipsFailed) {
      Logger.warn('Cache', 'playlist memberships load failed; keep current state');
      return;
    }
    this.playlistMembers.clear();
    for (const row of loaded) {
      this.playlistMembers.set(row.id, row);
    }
    const missing: PlaylistMemberRow[] = [];
    const playlists: Playlist[] = this.host.getPlaylists();
    for (const playlist of playlists) {
      for (let i = 0; i < playlist.songIds.length; i++) {
        const song: Song | undefined = this.host.songById(playlist.songIds[i]);
        if (song === undefined) {
          continue;
        }
        const songKey: string = SongKey.of(song);
        if (songKey.length === 0) {
          continue;
        }
        const id: string = this.playlistMemberId(playlist.id, songKey);
        if (this.playlistMembers.has(id)) {
          continue;
        }
        const row: PlaylistMemberRow = new PlaylistMemberRow();
        row.id = id;
        row.playlistId = playlist.id;
        row.songKey = songKey;
        row.member = 1;
        row.updatedAt = playlist.updatedAt > 0 ? playlist.updatedAt : Date.now();
        this.playlistMembers.set(id, row);
        missing.push(row);
      }
    }
    if (missing.length > 0) {
      this.playlists.upsertPlaylistMemberships(missing);
    }
    this.rebuildPlaylistSongIds();
  }

  /** 强制上传本机歌单、成员关系、歌曲元数据与 NAS 连接；返回上传条目数，-1 表示失败。 */
  async forceUploadLocalData(): Promise<number> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn()) {
      return -1;
    }
    const nasCount: number = await this.host.forceUploadNasConnections();
    if (nasCount < 0) {
      return -1;
    }
    const startedAt: number = Date.now();
    const locals: Playlist[] = this.host.localCloudPlaylists();
    const metaRows: SongMetaRow[] = this.host.buildSongMetaRows();
    if (locals.length === 0 && metaRows.length === 0 && nasCount === 0) {
      return 0;
    }
    const members: PlaylistMemberRow[] = [];
    this.playlistMembers.forEach((row: PlaylistMemberRow) => {
      members.push(row);
    });
    const listsOk: boolean = await cloudSyncService.tables.forceUploadPlaylists(context, locals);
    if (!listsOk) {
      return -1;
    }
    const membersOk: boolean = await cloudSyncService.tables.forceUploadPlaylistMembers(context, members);
    if (!membersOk) {
      return -1;
    }
    const metaOk: boolean = await cloudSyncService.tables.forceUploadSongMeta(context, metaRows);
    if (!metaOk) {
      return -1;
    }
    const tables: string[] = forceUploadTables();
    await cloudSyncService.syncNow(context, relationalStore.SyncMode.SYNC_MODE_TIME_FIRST, tables);
    if (cloudSyncService.phase !== CloudSyncPhase.SUCCESS ||
      cloudSyncService.lastSyncAt < startedAt) {
      return -1;
    }
    await this.host.reloadPlaylistsFromCloud();
    return locals.length + metaRows.length + nasCount;
  }

  async pushAllPlaylistMemberships(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn()) {
      return;
    }
    const rows: PlaylistMemberRow[] = [];
    this.playlistMembers.forEach((row: PlaylistMemberRow) => {
      rows.push(row);
    });
    await cloudSyncService.tables.uploadPlaylistMembersNow(context, rows);
  }

  async mergePlaylistMemberships(cloudRows: PlaylistMemberRow[]): Promise<void> {
    const cloudById: Map<string, PlaylistMemberRow> = new Map<string, PlaylistMemberRow>();
    const merged: PlaylistMemberRow[] = [];
    for (const row of cloudRows) {
      cloudById.set(row.id, row);
      const local: PlaylistMemberRow | undefined = this.playlistMembers.get(row.id);
      if (local === undefined || row.updatedAt > local.updatedAt) {
        this.playlistMembers.set(row.id, row);
        merged.push(row);
      }
    }
    if (merged.length > 0) {
      this.playlists.upsertPlaylistMemberships(merged);
    }
    const toPush: PlaylistMemberRow[] = [];
    this.playlistMembers.forEach((row: PlaylistMemberRow) => {
      const cloud: PlaylistMemberRow | undefined = cloudById.get(row.id);
      if (cloud === undefined || row.updatedAt > cloud.updatedAt) {
        toPush.push(row);
      }
    });
    this.rebuildPlaylistSongIds();
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (toPush.length > 0 && context !== undefined && this.host.cloudAccountLoggedIn()) {
      const pendingPlaylists: Set<string> = new Set<string>();
      for (const row of toPush) {
        pendingPlaylists.add(row.playlistId);
      }
      pendingPlaylists.forEach((playlistId: string) => {
        this.host.markPlaylistMembershipPending(playlistId);
      });
      cloudSyncService.queuePlaylistMemberUpload(context, toPush);
    }
  }

  rebuildPlaylistSongIds(): void {
    const idBySongKey: Map<string, string> = new Map<string, string>();
    const songs: Song[] = this.host.getSongs();
    for (const song of songs) {
      const songKey: string = SongKey.of(song);
      if (songKey.length > 0 && !idBySongKey.has(songKey)) {
        idBySongKey.set(songKey, song.id);
      }
    }
    const rowsByPlaylist: Map<string, PlaylistMemberRow[]> = new Map<string, PlaylistMemberRow[]>();
    const firstRowByPlaylist: Map<string, Map<string, PlaylistMemberRow>> =
      new Map<string, Map<string, PlaylistMemberRow>>();
    this.playlistMembers.forEach((row: PlaylistMemberRow) => {
      let list: PlaylistMemberRow[] | undefined = rowsByPlaylist.get(row.playlistId);
      if (list === undefined) {
        list = [];
        rowsByPlaylist.set(row.playlistId, list);
      }
      list.push(row);
      let keyMap: Map<string, PlaylistMemberRow> | undefined = firstRowByPlaylist.get(row.playlistId);
      if (keyMap === undefined) {
        keyMap = new Map<string, PlaylistMemberRow>();
        firstRowByPlaylist.set(row.playlistId, keyMap);
      }
      if (!keyMap.has(row.songKey)) {
        keyMap.set(row.songKey, row);
      }
    });
    let changed: boolean = false;
    const playlists: Playlist[] = this.host.getPlaylists();
    for (const playlist of playlists) {
      const memberRows: PlaylistMemberRow[] = rowsByPlaylist.get(playlist.id) ?? [];
      const memberByKey: Map<string, PlaylistMemberRow> | undefined = firstRowByPlaylist.get(playlist.id);
      const next: string[] = [];
      const seen: Set<string> = new Set<string>();
      // 保留本机现有顺序，只应用移除墓碑。
      for (const songId of playlist.songIds) {
        const song: Song | undefined = this.host.songById(songId);
        if (song === undefined) {
          if (!seen.has(songId)) {
            next.push(songId);
            seen.add(songId);
          }
          continue;
        }
        const songKey: string = SongKey.of(song);
        const state: PlaylistMemberRow | undefined = memberByKey !== undefined ? memberByKey.get(songKey) : undefined;
        if (state !== undefined && state.member === 0) {
          continue;
        }
        if (!seen.has(songId)) {
          next.push(songId);
          seen.add(songId);
        }
      }
      // 新同步到的成员按加入时间追加到末尾。
      const additions: PlaylistMemberRow[] = [];
      for (const row of memberRows) {
        if (row.member !== 1) {
          continue;
        }
        const resolved: string | undefined = idBySongKey.get(row.songKey);
        if (resolved !== undefined && !seen.has(resolved)) {
          additions.push(row);
        }
      }
      additions.sort((a: PlaylistMemberRow, b: PlaylistMemberRow) => a.updatedAt - b.updatedAt);
      for (const row of additions) {
        const resolved: string | undefined = idBySongKey.get(row.songKey);
        if (resolved !== undefined && !seen.has(resolved)) {
          next.push(resolved);
          seen.add(resolved);
        }
      }
      if (next.length !== playlist.songIds.length) {
        changed = true;
      } else {
        for (let i = 0; i < next.length; i++) {
          if (next[i] !== playlist.songIds[i]) {
            changed = true;
            break;
          }
        }
      }
      playlist.songIds = next;
    }
    if (changed) {
      this.host.setPlaylists(playlists.slice());
      this.host.bumpPlaylistVersion();
      this.playlists.savePlaylists(this.host.getPlaylists());
    }
  }

  createPlaylist(name: string): Playlist | undefined {
    const trimmed: string = name.trim();
    if (trimmed.length === 0) {
      return undefined;
    }
    const playlists: Playlist[] = this.host.getPlaylists();
    for (let i = 0; i < playlists.length; i++) {
      if (playlists[i].name === trimmed || I18n.displayPlaylistName(playlists[i]) === trimmed) {
        return undefined;
      }
    }
    const playlist: Playlist = new Playlist();
    playlist.id = CacheService.newUuid();
    const now: number = Date.now();
    playlist.createdAt = now;
    playlist.updatedAt = now;
    playlist.name = trimmed;
    this.host.setPlaylists(playlists.concat([playlist]));
    this.host.bumpPlaylistVersion();
    this.playlists.savePlaylists(this.host.getPlaylists());
    this.host.pushPlaylistToCloud(playlist).catch((err: BusinessError) => {
      noteFailure('Playlist', 'pushNewPlaylist', err);
    });
    return playlist;
  }

  /** 重命名自建歌单；空名、重名、歌单不存在或固定收藏歌单时返回 false。 */
  renamePlaylist(id: string, name: string): boolean {
    if (id === FAVORITE_PLAYLIST_ID) {
      return false;
    }
    const trimmed: string = name.trim();
    if (trimmed.length === 0) {
      return false;
    }
    const playlists: Playlist[] = this.host.getPlaylists();
    let target: Playlist | undefined = undefined;
    for (let i = 0; i < playlists.length; i++) {
      const item: Playlist = playlists[i];
      if (item.id === id) {
        target = item;
      } else if (item.name === trimmed || I18n.displayPlaylistName(item) === trimmed) {
        return false;
      }
    }
    if (target === undefined) {
      return false;
    }
    if (target.name === trimmed) {
      return true;
    }
    target.name = trimmed;
    target.updatedAt = Date.now();
    this.host.setPlaylists(playlists.slice());
    this.host.bumpPlaylistVersion();
    this.playlists.savePlaylists(this.host.getPlaylists());
    this.host.pushPlaylistToCloud(target).catch((err: BusinessError) => {
      noteFailure('Playlist', 'pushRenamedPlaylist', err);
    });
    return true;
  }

  deletePlaylist(id: string): void {
    // 「我的收藏」是固定歌单，不可删除
    if (id === FAVORITE_PLAYLIST_ID) {
      return;
    }
    const playlists: Playlist[] = this.host.getPlaylists();
    const next: Playlist[] = [];
    for (let i = 0; i < playlists.length; i++) {
      if (playlists[i].id !== id) {
        next.push(playlists[i]);
      }
    }
    if (next.length !== playlists.length) {
      this.host.setPlaylists(next);
      this.host.bumpPlaylistVersion();
      this.playlists.savePlaylists(this.host.getPlaylists());
      this.playlists.deletePlaylistMemberships(id);
      if (this.host.cloudAccountLoggedIn()) {
        this.host.removePlaylistFromCloud(id).catch((err: BusinessError) => {
          noteFailure('Playlist', 'removePlaylistFromCloud', err);
        });
      } else {
        // 同步关闭或未登录：先记录待删除，避免重新开启同步时被云端拉回。
        const context: common.UIAbilityContext | undefined = this.host.getContext();
        if (context !== undefined) {
          cloudSyncService.tables.queuePlaylistDelete(context, id);
        }
      }
    }
  }

  getPlaylist(id: string): Playlist | undefined {
    this.ensureCaches();
    return this.playlistIndex.get(id);
  }

  ensureFavoritesPlaylist(persist: boolean): void {
    let favorite: Playlist | undefined = undefined;
    const others: Playlist[] = [];
    const playlists: Playlist[] = this.host.getPlaylists();
    for (let i = 0; i < playlists.length; i++) {
      if (playlists[i].id === FAVORITE_PLAYLIST_ID) {
        favorite = playlists[i];
      } else {
        others.push(playlists[i]);
      }
    }
    if (favorite === undefined) {
      const created: Playlist = new Playlist();
      created.id = FAVORITE_PLAYLIST_ID;
      created.name = FAVORITE_PLAYLIST_DEFAULT_NAME;
      const now: number = Date.now();
      created.createdAt = now;
      created.updatedAt = now;
      this.host.setPlaylists([created].concat(others));
      this.host.bumpPlaylistVersion();
      if (persist) {
        this.playlists.savePlaylists(this.host.getPlaylists());
      }
      return;
    }
    let changed: boolean = false;
    if (favorite.createdAt <= 0) {
      favorite.createdAt = Date.now();
      changed = true;
    }
    if (favorite.updatedAt <= 0) {
      favorite.updatedAt = favorite.createdAt;
      changed = true;
    }
    if (favorite.name !== FAVORITE_PLAYLIST_DEFAULT_NAME) {
      favorite.name = FAVORITE_PLAYLIST_DEFAULT_NAME;
      changed = true;
    }
    if (this.host.getPlaylists().length === 0 || this.host.getPlaylists()[0].id !== FAVORITE_PLAYLIST_ID) {
      this.host.setPlaylists([favorite].concat(others));
      this.host.bumpPlaylistVersion();
      changed = true;
    }
    if (changed && persist) {
      this.playlists.savePlaylists(this.host.getPlaylists());
    }
  }

  /** 一次性把自建歌单 ID 迁移为 UUID，并补齐 createdAt / updatedAt。 */
  migratePlaylistIdsIfNeeded(playlistsOk: boolean): void {
    if (this.settings.getNumber('playlistIdScheme', 1) >= 2) {
      return;
    }
    if (!playlistsOk) {
      Logger.warn('Migration', 'playlist id migration skipped: load failed');
      return;
    }
    const now: number = Date.now();
    const playlists: Playlist[] = this.host.getPlaylists();
    const count: number = playlists.length;
    for (let i = 0; i < playlists.length; i++) {
      const playlist: Playlist = playlists[i];
      if (playlist.id !== FAVORITE_PLAYLIST_ID && !CacheService.isUuid(playlist.id)) {
        playlist.id = CacheService.newUuid();
      }
      if (playlist.createdAt <= 0) {
        playlist.createdAt = now - (count - i) * 1000;
      }
      if (playlist.updatedAt <= 0) {
        playlist.updatedAt = playlist.createdAt;
      }
    }
    this.playlists.savePlaylists(playlists);
    this.settings.putNumber('playlistIdScheme', 2);
    this.lifecycle.flushSync();
    this.host.bumpPlaylistVersion();
    Logger.info('Migration', `playlist ids migrated: ${count}`);
  }

  /** 返回新增数量；重复歌曲自动跳过。 */
  addSongsToPlaylist(id: string, songIds: string[]): number {
    const playlist: Playlist | undefined = this.getPlaylist(id);
    if (playlist === undefined) {
      return 0;
    }
    const addedIds: string[] = collectAddableSongIds(playlist.songIds, songIds,
      (songId: string): boolean => this.host.indexOfId(songId) >= 0);
    const added: number = addedIds.length;
    if (added > 0) {
      for (let i = 0; i < addedIds.length; i++) {
        playlist.songIds.push(addedIds[i]);
      }
      playlist.updatedAt = Date.now();
      this.host.setPlaylists(this.host.getPlaylists().slice());
      this.host.bumpPlaylistVersion();
      this.playlists.savePlaylists(this.host.getPlaylists());
      this.applyMembershipBatch(id, addedIds, 1);
      this.host.pushPlaylistToCloud(playlist).catch((err: BusinessError) => {
        noteFailure('Playlist', 'pushPlaylistAfterAddSongs', err);
      });
      if (id === FAVORITE_PLAYLIST_ID) {
        const current: Song | undefined = this.host.getCurrentSong();
        if (current !== undefined && new Set<string>(songIds).has(current.id)) {
          this.host.setAudioFavoriteState(true);
        }
      }
    }
    return added;
  }

  /** 批量移出歌单，返回实际移出的数量。 */
  removeSongsFromPlaylist(playlistId: string, songIds: string[]): number {
    const playlist: Playlist | undefined = this.getPlaylist(playlistId);
    if (playlist === undefined || songIds.length === 0) {
      return 0;
    }
    const partition: SongIdPartition = partitionSongIds(playlist.songIds, songIds);
    const removed: number = partition.removed.length;
    if (removed > 0) {
      playlist.songIds = partition.next;
      playlist.updatedAt = Date.now();
      this.host.setPlaylists(this.host.getPlaylists().slice());
      this.host.bumpPlaylistVersion();
      this.playlists.savePlaylists(this.host.getPlaylists());
      this.applyMembershipBatch(playlistId, partition.removed, 0);
      this.host.pushPlaylistToCloud(playlist).catch((err: BusinessError) => {
        noteFailure('Playlist', 'pushPlaylistAfterRemoveSongs', err);
      });
      const songs: Song[] = this.host.getSongs();
      const currentIndex: number = this.host.getCurrentIndex();
      if (playlistId === FAVORITE_PLAYLIST_ID && currentIndex >= 0 &&
        currentIndex < songs.length && new Set<string>(songIds).has(songs[currentIndex].id)) {
        this.host.setAudioFavoriteState(false);
      }
    }
    return removed;
  }

  removeIdsFromPlaylists(ids: string[]): void {
    let changed: boolean = false;
    const playlists: Playlist[] = this.host.getPlaylists();
    const pendingPlaylists: string[] = [];
    const allRows: PlaylistMemberRow[] = [];
    for (let i = 0; i < playlists.length; i++) {
      const playlist: Playlist = playlists[i];
      const partition: SongIdPartition = partitionSongIds(playlist.songIds, ids);
      if (partition.removed.length > 0) {
        const rows: PlaylistMemberRow[] = this.buildMembershipRows(playlist.id, partition.removed, 0);
        if (rows.length > 0) {
          pendingPlaylists.push(playlist.id);
          for (let rowIndex = 0; rowIndex < rows.length; rowIndex++) {
            allRows.push(rows[rowIndex]);
          }
        }
        playlist.songIds = partition.next;
        playlist.updatedAt = Date.now();
        changed = true;
        this.host.pushPlaylistToCloud(playlist).catch((err: BusinessError) => {
          noteFailure('Playlist', 'pushPlaylistAfterRemoveIds', err);
        });
      }
    }
    if (allRows.length > 0) {
      this.commitMembershipRows(pendingPlaylists, allRows);
    }
    if (changed) {
      this.host.setPlaylists(playlists.slice());
      this.host.bumpPlaylistVersion();
      this.playlists.savePlaylists(this.host.getPlaylists());
    }
  }

  prunePlaylists(): void {
    let changed: boolean = false;
    const playlists: Playlist[] = this.host.getPlaylists();
    for (let i = 0; i < playlists.length; i++) {
      const playlist: Playlist = playlists[i];
      const next: string[] = playlist.songIds.filter((id: string) => this.host.indexOfId(id) >= 0);
      if (next.length !== playlist.songIds.length) {
        playlist.songIds = next;
        changed = true;
      }
    }
    if (changed) {
      this.host.setPlaylists(playlists.slice());
      this.host.bumpPlaylistVersion();
      this.playlists.savePlaylists(this.host.getPlaylists());
    }
  }

  private ensureCaches(): void {
    if (this.playlistCacheSource === this.host.getPlaylists() &&
      this.playlistVersionAtCache === this.host.getPlaylistVersion()) {
      return;
    }
    this.playlistCacheSource = this.host.getPlaylists();
    this.playlistVersionAtCache = this.host.getPlaylistVersion();
    this.playlistIndex.clear();
    for (let i = 0; i < this.host.getPlaylists().length; i++) {
      const playlist: Playlist = this.host.getPlaylists()[i];
      this.playlistIndex.set(playlist.id, playlist);
    }
  }

  private playlistMemberId(playlistId: string, songKey: string): string {
    return `${playlistId}${PLAYLIST_MEMBER_SEPARATOR}${songKey}`;
  }

  private setPlaylistMembership(playlistId: string, songId: string, member: number): void {
    this.applyMembershipBatch(playlistId, [songId], member);
  }

  private applyMembershipBatch(playlistId: string, songIds: string[], member: number): PlaylistMemberRow[] {
    const rows: PlaylistMemberRow[] = this.buildMembershipRows(playlistId, songIds, member);
    if (rows.length === 0) {
      return rows;
    }
    this.commitMembershipRows([playlistId], rows);
    return rows;
  }

  private buildMembershipRows(playlistId: string, songIds: string[], member: number): PlaylistMemberRow[] {
    const rows: PlaylistMemberRow[] = [];
    const rowById: Map<string, PlaylistMemberRow> = new Map<string, PlaylistMemberRow>();
    const now: number = Date.now();
    for (let i = 0; i < songIds.length; i++) {
      const song: Song | undefined = this.host.songById(songIds[i]);
      if (song === undefined) {
        continue;
      }
      const songKey: string = SongKey.of(song);
      if (songKey.length === 0) {
        continue;
      }
      const id: string = this.playlistMemberId(playlistId, songKey);
      const existing: PlaylistMemberRow | undefined = this.playlistMembers.get(id);
      const row: PlaylistMemberRow = existing !== undefined ? existing : new PlaylistMemberRow();
      row.id = id;
      row.playlistId = playlistId;
      row.songKey = songKey;
      row.member = member;
      row.updatedAt = now;
      this.playlistMembers.set(id, row);
      if (!rowById.has(id)) {
        rows.push(row);
      }
      rowById.set(id, row);
    }
    return rows;
  }

  private commitMembershipRows(playlistIds: string[], rows: PlaylistMemberRow[]): void {
    this.playlists.upsertPlaylistMemberships(rows);
    for (let i = 0; i < playlistIds.length; i++) {
      this.host.markPlaylistMembershipPending(playlistIds[i]);
    }
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn()) {
      return;
    }
    cloudSyncService.queuePlaylistMemberUpload(context, rows);
  }
}
