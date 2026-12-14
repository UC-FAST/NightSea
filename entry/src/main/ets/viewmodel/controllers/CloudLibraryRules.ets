import { SongKey } from '../../common/SongKey';
import { Song } from '../../model/Song';
import { FAVORITE_PLAYLIST_ID } from '../../model/Playlist';
import { SongMetaRow } from '../../model/SongMetaRow';
import { SongFileRow } from '../../model/SongFileRow';
import { CoverFileRow } from '../../model/CoverFileRow';
import {
  CloudBadgeUiState, resolveFavoriteBadgeState, resolvePlaylistBadgeState
} from '../../model/CloudBadgeUiState';
import { CloudSyncBadgeState } from '../../model/CloudSyncBadgeState';
import { buildCloudOnlySong } from '../../service/cloud/CloudLibraryMerge';
import { isDeletedSongMeta } from '../../service/cloud/CloudSongTombstone';

/** 复制云角标快照：未变化的 Set 复用引用；只有修改字段时才创建新 Set。 */
export function copyCloudBadge(current: CloudBadgeUiState): CloudBadgeUiState {
  const next: CloudBadgeUiState = new CloudBadgeUiState();
  next.songFileKeys = current.songFileKeys;
  next.songUploadingKeys = current.songUploadingKeys;
  next.songStatusReady = current.songStatusReady;
  next.playlistKeys = current.playlistKeys;
  next.pendingPlaylistKeys = current.pendingPlaylistKeys;
  next.pendingPlaylistMemberKeys = current.pendingPlaylistMemberKeys;
  next.playlistStatusReady = current.playlistStatusReady;
  next.playlistMemberStatusReady = current.playlistMemberStatusReady;
  next.nasConnectionKeys = current.nasConnectionKeys;
  next.pendingNasConnectionKeys = current.pendingNasConnectionKeys;
  next.nasConnectionStatusReady = current.nasConnectionStatusReady;
  next.syncing = current.syncing;
  return next;
}

/**
 * 歌曲云角标（快照部分）：调用方已依次处理在线条目、未登录与下载中短路。
 */
export function resolveSongCloudBadge(song: Song, badge: CloudBadgeUiState): number {
  const key: string = SongKey.of(song);
  if (key.length > 0 && badge.songUploadingKeys.has(key)) {
    return CloudSyncBadgeState.UPLOADING;
  }
  if (!badge.songStatusReady) {
    return CloudSyncBadgeState.LOADING;
  }
  if (key.length === 0) {
    return CloudSyncBadgeState.NOT_UPLOADED;
  }
  if (song.cloudOnly) {
    return CloudSyncBadgeState.UPLOADED;
  }
  if (badge.songFileKeys.has(key)) {
    return CloudSyncBadgeState.CLOUD_AND_LOCAL;
  }
  return CloudSyncBadgeState.NOT_UPLOADED;
}

/** NAS 连接行云角标（快照部分）：调用方已处理未登录。 */
export function resolveNasConnectionBadge(connectionId: string, badge: CloudBadgeUiState): number {
  return resolvePlaylistBadgeState(badge.nasConnectionStatusReady,
    badge.pendingNasConnectionKeys.has(connectionId),
    false,
    badge.nasConnectionKeys.has(connectionId));
}

/** 歌单云角标（快照部分）：调用方已处理未登录。 */
export function resolvePlaylistCloudBadge(playlistId: string, badge: CloudBadgeUiState): number {
  const isFavorite: boolean = playlistId === FAVORITE_PLAYLIST_ID;
  if (!badge.playlistMemberStatusReady || (!isFavorite && !badge.playlistStatusReady)) {
    return CloudSyncBadgeState.LOADING;
  }
  if (isFavorite) {
    return resolveFavoriteBadgeState(true, badge.pendingPlaylistMemberKeys.has(playlistId));
  }
  return resolvePlaylistBadgeState(true,
    badge.pendingPlaylistKeys.has(playlistId),
    badge.pendingPlaylistMemberKeys.has(playlistId),
    badge.playlistKeys.has(playlistId));
}

/** 向集合副本追加非空且不存在的 ID；无新增时返回 undefined（调用方不替换快照）。 */
export function addPendingKeys(current: Set<string>, ids: string[]): Set<string> | undefined {
  const next: Set<string> = new Set<string>(current);
  let changed: boolean = false;
  for (const id of ids) {
    if (id.length > 0 && !next.has(id)) {
      next.add(id);
      changed = true;
    }
  }
  return changed ? next : undefined;
}

/** 上传开始：未在云端且未在上传中的 songKey 进入上传集合；无新增时返回 undefined。 */
export function addUploadingKeys(fileKeys: Set<string>, uploadingKeys: Set<string>,
  rows: SongFileRow[]): Set<string> | undefined {
  const uploading: Set<string> = new Set<string>(uploadingKeys);
  let changed: boolean = false;
  for (const row of rows) {
    if (row.songKey.length > 0 && !fileKeys.has(row.songKey) &&
      !uploading.has(row.songKey)) {
      uploading.add(row.songKey);
      changed = true;
    }
  }
  return changed ? uploading : undefined;
}

/** 本地云表 songfiles 汇总：有效 key 集合、条数与音频+封面字节数。 */
export class CloudFileSummary {
  fileKeys: Set<string> = new Set<string>();
  count: number = 0;
  bytes: number = 0;
}

export function summarizeCloudFiles(rows: SongFileRow[], coverRows: CoverFileRow[],
  excludedKeys: Set<string>): CloudFileSummary {
  const summary: CloudFileSummary = new CloudFileSummary();
  const coverSizes: Map<string, number> = new Map<string, number>();
  for (const cover of coverRows) {
    if (cover.songKey.length > 0) {
      coverSizes.set(cover.songKey, Math.max(0, cover.sizeBytes));
    }
  }
  for (const row of rows) {
    if (row.songKey.length > 0 && !excludedKeys.has(row.songKey)) {
      summary.fileKeys.add(row.songKey);
      summary.count++;
      summary.bytes += Math.max(0, row.sizeBytes);
      const coverSize: number | undefined = coverSizes.get(row.songKey);
      if (coverSize !== undefined) {
        summary.bytes += coverSize;
      }
    }
  }
  return summary;
}

/** 已出现在云端文件集合中的 key 不再算上传中。 */
export function retainUploadingKeys(uploadingKeys: Set<string>, fileKeys: Set<string>): Set<string> {
  const uploading: Set<string> = new Set<string>();
  uploadingKeys.forEach((key: string) => {
    if (!fileKeys.has(key)) {
      uploading.add(key);
    }
  });
  return uploading;
}

/** songmeta 中带删除墓碑且 key 非空的 songKey。 */
export function collectDeletedMetaKeys(metas: SongMetaRow[]): Set<string> {
  const deletedKeys: Set<string> = new Set<string>();
  for (const meta of metas) {
    if (isDeletedSongMeta(meta) && meta.songKey.length > 0) {
      deletedKeys.add(meta.songKey);
    }
  }
  return deletedKeys;
}

/** songmeta 按墓碑拆分为存活 key 与删除 key；空 key 忽略。 */
export class CloudMetaKeySets {
  liveKeys: Set<string> = new Set<string>();
  deletedKeys: Set<string> = new Set<string>();
}

export function partitionSongMetaKeys(metas: SongMetaRow[]): CloudMetaKeySets {
  const sets: CloudMetaKeySets = new CloudMetaKeySets();
  for (const meta of metas) {
    if (meta.songKey.length === 0) {
      continue;
    }
    if (isDeletedSongMeta(meta)) {
      sets.deletedKeys.add(meta.songKey);
    } else {
      sets.liveKeys.add(meta.songKey);
    }
  }
  return sets;
}

/** songfiles 中非空的 songKey。 */
export function collectSongFileKeys(files: SongFileRow[]): Set<string> {
  const fileKeys: Set<string> = new Set<string>();
  for (const row of files) {
    if (row.songKey.length > 0) {
      fileKeys.add(row.songKey);
    }
  }
  return fileKeys;
}

/** 云端删除对齐决策：移除哪些条目、保留多少本地副本、哪些歌曲需清空 cloudPath。 */
export class DeletedSongsPlan {
  staleIds: string[] = [];
  staleKeys: string[] = [];
  keptLocalCount: number = 0;
  clearCloudPathSongs: Song[] = [];
}

export function planDeletedSongsReconcile(songs: Song[], cloudKeys: Set<string>,
  deletedKeys: Set<string>): DeletedSongsPlan {
  const plan: DeletedSongsPlan = new DeletedSongsPlan();
  for (const song of songs) {
    const key: string = SongKey.of(song);
    if (key.length === 0) {
      continue;
    }
    const tombstoned: boolean = deletedKeys.has(key);
    if (tombstoned) {
      if (song.cloudOnly) {
        // 没有本地文件可保留，移除纯云端条目。
        plan.staleIds.push(song.id);
        plan.staleKeys.push(key);
        continue;
      }
      // 已下载/独立本地副本保留在曲库；清空 cloudPath 后作为本地歌曲显示为“未上传”。
      if (song.cloudPath.length > 0) {
        plan.clearCloudPathSongs.push(song);
      }
      plan.keptLocalCount++;
      continue;
    }
    // 没有墓碑时只清理确实缺失的纯云端条目；本地条目一律不因云端缺失删除。
    if (song.cloudOnly && !cloudKeys.has(key)) {
      plan.staleIds.push(song.id);
      plan.staleKeys.push(key);
    }
  }
  return plan;
}

/** 需要清理的云端音频行：被移除条目的 key，加上仍有音频行的墓碑 key（去重、保持顺序）。 */
export function collectCloudFileCleanupKeys(staleKeys: string[], deletedKeys: Set<string>,
  fileKeys: Set<string>): string[] {
  const cleanupKeys: string[] = staleKeys.slice();
  deletedKeys.forEach((key: string) => {
    // 墓碑对应的独立本地文件保留，但残留的云端音频行/文件需要清理。
    if (fileKeys.has(key) && cleanupKeys.indexOf(key) < 0) {
      cleanupKeys.push(key);
    }
  });
  return cleanupKeys;
}

/** 云端音频对齐首轮决策：失去音频行的 cloudOnly 条目与墓碑命中的本地副本。 */
export class CloudAudioReconcilePlan {
  cloudOnlyRemoveIds: string[] = [];
  clearCloudPathSongs: Song[] = [];
}

export function planCloudAudioReconcile(songs: Song[], fileKeys: Set<string>, metaSynced: boolean,
  deletedKeys: Set<string>): CloudAudioReconcilePlan {
  const plan: CloudAudioReconcilePlan = new CloudAudioReconcilePlan();
  for (const song of songs) {
    const key: string = SongKey.of(song);
    if (key.length === 0 || fileKeys.has(key)) {
      continue;
    }
    if (song.cloudOnly) {
      plan.cloudOnlyRemoveIds.push(song.id);
      continue;
    }
    // 墓碑命中的已下载/本地副本保留；只断开云端关联，等待用户手动再次上传。
    if (metaSynced && deletedKeys.has(key)) {
      if (song.cloudPath.length > 0) {
        plan.clearCloudPathSongs.push(song);
      }
      continue;
    }
    // 没有墓碑时缺少 meta 不删除本地副本，等待完整同步/用户确认。
  }
  return plan;
}

/** songmeta 仍存在但 songfiles 消失的本地副本：只清 cloudPath（仅清理云端音频）。 */
export function selectMetaOnlyCloudPathClears(songs: Song[], fileKeys: Set<string>,
  metaKeys: Set<string>): Song[] {
  const cleared: Song[] = [];
  for (const song of songs) {
    const key: string = SongKey.of(song);
    if (key.length === 0 || fileKeys.has(key) || song.cloudOnly || song.cloudPath.length === 0) {
      continue;
    }
    if (metaKeys.has(key)) {
      cleared.push(song);
    }
  }
  return cleared;
}

/** 接续候选：有云端路径且有存活 songmeta 的 songfiles 行。now 每行取一次，与原实现一致。 */
export function buildContinuationCandidates(metas: SongMetaRow[], files: SongFileRow[],
  now: () => number): Song[] {
  const metaByKey: Map<string, SongMetaRow> = new Map<string, SongMetaRow>();
  for (const meta of metas) {
    if (!isDeletedSongMeta(meta)) {
      metaByKey.set(meta.songKey, meta);
    }
  }
  const candidates: Song[] = [];
  for (const row of files) {
    if (row.songKey.length === 0 || row.cloudPath.length === 0) {
      continue;
    }
    const meta: SongMetaRow | undefined = metaByKey.get(row.songKey);
    if (meta === undefined) {
      continue;
    }
    candidates.push(buildCloudOnlySong(meta, row, now()));
  }
  return candidates;
}
