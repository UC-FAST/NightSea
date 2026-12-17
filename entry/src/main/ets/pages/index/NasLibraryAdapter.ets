import { PinyinHelper } from '../../common/PinyinHelper';
import { SongGroup } from '../../common/library/LibraryTypes';
import { webDavConnectionSubtitle } from '../../common/WebDavPath';
import { formatBytes, Song } from '../../model/Song';
import { WebDavBrowserItem } from '../../model/WebDavBrowserItem';
import { WebDavConnection, WebDavEntry } from '../../model/WebDavConnection';
import {
  WebDavOnlineMetadataResult, WebDavOnlineMetadataTarget
} from '../../service/webdav/WebDavOnlineMetadataController';
import { dlnaFolderDisplayName } from '../../service/dlna/DlnaCatalogCache';

class NasCachedMetadata {
  size: number = 0;
  modifiedAt: number = 0;
  result: WebDavOnlineMetadataResult = new WebDavOnlineMetadataResult();
}

/** 把 WebDAV 连接与远端目录映射为曲库标准分组/歌曲模型，供根列表与二级页复用。 */
export class NasLibraryAdapter {
  private groupCache: Map<string, SongGroup> = new Map<string, SongGroup>();
  private groups: SongGroup[] = [];
  private lastConnections: WebDavConnection[] | undefined = undefined;
  private lastSearchText: string = '';
  private lastGroupAscending: boolean = true;
  private currentGroupCache: SongGroup | undefined = undefined;
  private songs: Song[] = [];
  private songById: Map<string, Song> = new Map<string, Song>();
  private entryBySongId: Map<string, WebDavEntry> = new Map<string, WebDavEntry>();
  private metadataAttempted: Set<string> = new Set<string>();
  private metadataCache: Map<string, NasCachedMetadata> = new Map<string, NasCachedMetadata>();
  private metadataPath: string = '';
  private lastEntries: WebDavBrowserItem[] | undefined = undefined;
  private lastConnectionId: string = '';
  private lastConnectionName: string = '';
  private lastPath: string = '';

  /** 连接根列表：名称/地址搜索，按名称拼音排序；不加载远端目录。 */
  connectionGroups(connections: WebDavConnection[], searchText: string, ascending: boolean): SongGroup[] {
    if (this.lastConnections === connections && this.lastSearchText === searchText &&
      this.lastGroupAscending === ascending) {
      return this.groups;
    }
    this.lastConnections = connections;
    this.lastSearchText = searchText;
    this.lastGroupAscending = ascending;
    const query: string = searchText.trim();
    const visible: WebDavConnection[] = [];
    for (let i = 0; i < connections.length; i++) {
      const connection: WebDavConnection = connections[i];
      if (query.length > 0 && !PinyinHelper.matches(connection.name, query) &&
        !PinyinHelper.matches(webDavConnectionSubtitle(connection), query)) {
        continue;
      }
      visible.push(connection);
    }
    visible.sort((left: WebDavConnection, right: WebDavConnection): number => {
      const result: number = left.name.localeCompare(right.name, 'zh-Hans-CN');
      return result !== 0 ? result : left.id.localeCompare(right.id);
    });
    if (!ascending) {
      visible.reverse();
    }
    const next: SongGroup[] = [];
    const nextCache: Map<string, SongGroup> = new Map<string, SongGroup>();
    for (let i = 0; i < visible.length; i++) {
      const connection: WebDavConnection = visible[i];
      let group: SongGroup | undefined = this.groupCache.get(connection.id);
      if (group === undefined) {
        group = new SongGroup();
      }
      group.key = connection.id;
      group.title = connection.name;
      group.subtitle = webDavConnectionSubtitle(connection);
      group.coverPath = '';
      group.songs = [];
      group.countText = '';
      group.showCount = false;
      group.iconName = 'externaldrive-3';
      next.push(group);
      nextCache.set(connection.id, group);
    }
    this.groupCache = nextCache;
    this.groups = next;
    return this.groups;
  }

  /** 当前远端目录组：标题为连接名或当前文件夹名，songs 为当前目录条目。 */
  currentGroup(connectionId: string, connectionName: string, currentPath: string,
    entries: WebDavBrowserItem[]): SongGroup {
    if (this.currentGroupCache !== undefined && this.lastEntries === entries &&
      this.lastConnectionId === connectionId && this.lastConnectionName === connectionName &&
      this.lastPath === currentPath) {
      return this.currentGroupCache;
    }
    this.lastEntries = entries;
    this.lastConnectionId = connectionId;
    this.lastConnectionName = connectionName;
    this.lastPath = currentPath;
    this.rebuildSongs(connectionId, currentPath, entries);
    const group: SongGroup = new SongGroup();
    group.key = connectionId;
    group.title = this.currentFolderTitle(currentPath, connectionName);
    group.subtitle = currentPath;
    group.coverPath = '';
    group.songs = this.songs;
    group.countText = '';
    group.showCount = false;
    group.iconName = '';
    this.currentGroupCache = group;
    return group;
  }

  /** 选中 ID 转回远端条目；只返回音频文件，文件夹不参与下载。 */
  entriesForSelectedIds(ids: string[]): WebDavEntry[] {
    const result: WebDavEntry[] = [];
    for (let i = 0; i < ids.length; i++) {
      const entry: WebDavEntry | undefined = this.entryBySongId.get(ids[i]);
      if (entry !== undefined && !entry.isDirectory) {
        result.push(entry);
      }
    }
    return result;
  }

  entryForSong(song: Song): WebDavEntry | undefined {
    return this.entryBySongId.get(song.id);
  }

  /** 当前目录重建后的 Song 实例；用于判断数据源里的对象是否已过期。 */
  currentSong(songId: string): Song | undefined {
    return this.songById.get(songId);
  }

  /** 当前目录音频，保持传入顺序；文件夹不参与播放全部/在线队列。 */
  audioSongs(songs: Song[]): Song[] {
    const result: Song[] = [];
    for (let i = 0; i < songs.length; i++) {
      if (!this.isDirectorySong(songs[i])) {
        result.push(songs[i]);
      }
    }
    return result;
  }

  isDirectorySong(song: Song): boolean {
    const entry: WebDavEntry | undefined = this.entryBySongId.get(song.id);
    return entry !== undefined && entry.isDirectory;
  }

  iconForSong(song: Song): string {
    return this.isDirectorySong(song) ? 'folder' : '';
  }

  connectionForGroupKey(key: string, connections: WebDavConnection[]): WebDavConnection | undefined {
    for (let i = 0; i < connections.length; i++) {
      if (connections[i].id === key) {
        return connections[i];
      }
    }
    return undefined;
  }

  /** 离开远端目录时释放条目缓存，避免继续用旧目录判断选中项。 */
  resetBrowsing(): void {
    this.currentGroupCache = undefined;
    this.lastEntries = undefined;
    this.lastConnectionId = '';
    this.lastConnectionName = '';
    this.lastPath = '';
    this.songs = [];
    this.songById = new Map<string, Song>();
    this.entryBySongId = new Map<string, WebDavEntry>();
    this.metadataAttempted = new Set<string>();
    this.metadataCache = new Map<string, NasCachedMetadata>();
    this.metadataPath = '';
  }

  /** 为可见行构造元数据请求；目录、已尝试或已缓存歌曲返回 undefined。 */
  metadataTarget(song: Song): WebDavOnlineMetadataTarget | undefined {
    if (!song.onlineOnly || this.metadataAttempted.has(song.id)) {
      return undefined;
    }
    const entry: WebDavEntry | undefined = this.entryBySongId.get(song.id);
    if (entry === undefined || entry.isDirectory || entry.path.length === 0) {
      return undefined;
    }
    const cached: NasCachedMetadata | undefined = this.metadataCache.get(song.id);
    if (cached !== undefined && cached.size === entry.size &&
      cached.modifiedAt === entry.modifiedAt) {
      return undefined;
    }
    const target: WebDavOnlineMetadataTarget = new WebDavOnlineMetadataTarget();
    target.songId = song.id;
    target.connectionId = song.remoteConnectionId;
    target.remotePath = entry.path;
    target.size = entry.size;
    target.modifiedAt = entry.modifiedAt;
    target.fallbackTitle = song.title;
    target.fallbackArtist = song.artist;
    target.fallbackAlbum = song.album;
    return target;
  }

  /** 失败或过期请求不再重复触发，直到目录重新加载。 */
  markMetadataAttempted(songId: string): void {
    this.metadataAttempted.add(songId);
  }

  /** 应用异步元数据；结果按 size/modifiedAt 缓存，刷新目录后可直接回填。 */
  applyMetadata(target: WebDavOnlineMetadataTarget, result: WebDavOnlineMetadataResult): boolean {
    const entry: WebDavEntry | undefined = this.entryBySongId.get(target.songId);
    if (entry === undefined || entry.isDirectory || entry.size !== target.size ||
      entry.modifiedAt !== target.modifiedAt) {
      return false;
    }
    let cached: NasCachedMetadata | undefined = this.metadataCache.get(target.songId);
    if (cached === undefined || cached.size !== target.size ||
      cached.modifiedAt !== target.modifiedAt) {
      cached = new NasCachedMetadata();
      cached.size = target.size;
      cached.modifiedAt = target.modifiedAt;
    }
    if (result.title.length > 0) {
      cached.result.title = result.title;
    }
    if (result.artist.length > 0) {
      cached.result.artist = result.artist;
    }
    if (result.album.length > 0) {
      cached.result.album = result.album;
    }
    if (result.durationMs > 0) {
      cached.result.durationMs = result.durationMs;
    }
    if (result.coverPath.length > 0) {
      cached.result.coverPath = result.coverPath;
    }
    this.metadataCache.set(target.songId, cached);

    const song: Song | undefined = this.songById.get(target.songId);
    if (song === undefined) {
      return false;
    }
    this.applyCachedToSong(song, entry, cached);
    return true;
  }

  private applyCachedToSong(song: Song, entry: WebDavEntry, cached: NasCachedMetadata): void {
    if (cached.size !== entry.size || cached.modifiedAt !== entry.modifiedAt) {
      return;
    }
    if (cached.result.title.length > 0) {
      song.title = cached.result.title;
    }
    if (cached.result.artist.length > 0) {
      song.artist = cached.result.artist;
    }
    if (cached.result.album.length > 0) {
      song.album = cached.result.album;
    }
    if (cached.result.durationMs > 0) {
      song.durationMs = cached.result.durationMs;
    }
    if (cached.result.coverPath.length > 0) {
      song.coverPath = cached.result.coverPath;
    }
    this.metadataAttempted.add(song.id);
  }

  private currentFolderTitle(path: string, connectionName: string): string {
    if (path === '/') {
      return connectionName;
    }
    const dlnaTitle: string = dlnaFolderDisplayName(this.lastConnectionId, path);
    if (dlnaTitle.length > 0) {
      return dlnaTitle;
    }
    const slash: number = path.lastIndexOf('/');
    const name: string = slash >= 0 ? path.substring(slash + 1) : path;
    return name.length > 0 ? name : connectionName;
  }

  private rebuildSongs(connectionId: string, currentPath: string, entries: WebDavBrowserItem[]): void {
    const songs: Song[] = [];
    const songById: Map<string, Song> = new Map<string, Song>();
    const entryBySongId: Map<string, WebDavEntry> = new Map<string, WebDavEntry>();
    this.metadataAttempted = new Set<string>();
    const metadataKey: string = `${connectionId}|${currentPath}`;
    if (this.metadataPath !== metadataKey) {
      this.metadataCache = new Map<string, NasCachedMetadata>();
      this.metadataPath = metadataKey;
    }
    const dlnaFolderName: string = dlnaFolderDisplayName(connectionId, currentPath);
    const folderLabel: string = dlnaFolderName.length > 0 ? dlnaFolderName : currentPath;
    for (let i = 0; i < entries.length; i++) {
      const entry: WebDavEntry = entries[i].entry;
      const song: Song = new Song();
      song.id = `nas:${connectionId}:${entry.path}`;
      song.title = entry.title.length > 0 ? entry.title : entry.name;
      song.artist = entry.artist.length > 0 ? entry.artist
        : (currentPath !== '/'
          ? folderLabel
          : (this.lastConnectionName.length > 0 ? this.lastConnectionName : '/'));
      song.album = entry.album.length > 0 ? entry.album
        : (entry.isDirectory ? '' : formatBytes(entry.size));
      song.durationMs = entry.durationMs;
      song.size = entry.size;
      song.addedAt = entry.modifiedAt;
      song.sourcePath = entry.path;
      song.folder = currentPath;
      song.onlineOnly = true;
      song.remoteConnectionId = connectionId;
      const cached: NasCachedMetadata | undefined = this.metadataCache.get(song.id);
      if (cached !== undefined) {
        this.applyCachedToSong(song, entry, cached);
      }
      if (!entry.isDirectory && (entry.artist.length > 0 || entry.album.length > 0 ||
        entry.durationMs > 0 || entry.title.length > 0)) {
        this.metadataAttempted.add(song.id);
      }
      songs.push(song);
      songById.set(song.id, song);
      entryBySongId.set(song.id, entry);
    }
    this.songs = songs;
    this.songById = songById;
    this.entryBySongId = entryBySongId;
  }
}
