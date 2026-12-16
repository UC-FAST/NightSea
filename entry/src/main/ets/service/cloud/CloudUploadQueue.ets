import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { CoverFileRow } from '../../model/CoverFileRow';
import { PlaylistMemberRow } from '../../model/PlaylistMemberRow';
import { SongMetaRow } from '../../model/SongMetaRow';
import { noteFailure } from '../../common/SafeTask';
import { CLOUD_SYNC_DEBOUNCE_MS } from '../../common/Timing';
import {
  TABLE_PLAYLIST_MEMBERS, TABLE_SONG_COVERS, TABLE_SONG_META
} from './CloudTableDefinitions';

const SONG_META_DEBOUNCE_MS: number = 5000;

interface CloudUploadQueueDeps {
  setContext: (context: common.UIAbilityContext) => void;
  applySongMeta: (context: common.UIAbilityContext, rows: SongMetaRow[],
    fullUpload: boolean, partial: boolean) => Promise<boolean>;
  applyCoverFiles: (context: common.UIAbilityContext, rows: CoverFileRow[]) => Promise<boolean>;
  applyPlaylistMembers: (context: common.UIAbilityContext,
    rows: PlaylistMemberRow[]) => Promise<boolean>;
  requestSync: (context: common.UIAbilityContext, table: string) => void;
}

export class CloudUploadQueue {
  private deps: CloudUploadQueueDeps;
  private pendingSongMeta: Map<string, SongMetaRow> | undefined = undefined;
  private pendingSongMetaFull: boolean = false;
  private pendingSongMetaPartial: boolean = false;
  private songMetaTimer: number = 0;
  private pendingCoverFiles: CoverFileRow[] | undefined = undefined;
  private coverFileTimer: number = 0;
  private pendingPlaylistMembers: PlaylistMemberRow[] | undefined = undefined;
  private playlistMemberTimer: number = 0;

  constructor(deps: CloudUploadQueueDeps) {
    this.deps = deps;
  }

  queueSongMetaUpload(context: common.UIAbilityContext, rows: SongMetaRow[],
    fullUpload: boolean = false, partial: boolean = false): void {
    this.deps.setContext(context);
    if (fullUpload && !partial) {
      const replaced: Map<string, SongMetaRow> = new Map<string, SongMetaRow>();
      for (let i = 0; i < rows.length; i++) {
        if (rows[i].songKey.length > 0) {
          replaced.set(rows[i].songKey, rows[i]);
        }
      }
      this.pendingSongMeta = replaced;
      this.pendingSongMetaFull = true;
      this.pendingSongMetaPartial = false;
    } else {
      const merged: Map<string, SongMetaRow> = this.pendingSongMeta !== undefined
        ? this.pendingSongMeta : new Map<string, SongMetaRow>();
      for (let i = 0; i < rows.length; i++) {
        if (rows[i].songKey.length > 0) {
          merged.set(rows[i].songKey, rows[i]);
        }
      }
      this.pendingSongMeta = merged;
      this.pendingSongMetaFull = this.pendingSongMetaFull || fullUpload;
      this.pendingSongMetaPartial = this.pendingSongMetaPartial || partial;
    }
    if (this.songMetaTimer !== 0) {
      clearTimeout(this.songMetaTimer);
    }
    this.songMetaTimer = setTimeout(() => {
      this.songMetaTimer = 0;
      const pendingMap: Map<string, SongMetaRow> | undefined = this.pendingSongMeta;
      const full: boolean = this.pendingSongMetaFull;
      const partial: boolean = this.pendingSongMetaPartial;
      this.pendingSongMeta = undefined;
      this.pendingSongMetaFull = false;
      this.pendingSongMetaPartial = false;
      if (pendingMap === undefined) {
        return;
      }
      const pending: SongMetaRow[] = [];
      pendingMap.forEach((row: SongMetaRow) => {
        pending.push(row);
      });
      this.deps.applySongMeta(context, pending, full, partial).then((changed: boolean) => {
        if (changed) {
          this.deps.requestSync(context, TABLE_SONG_META);
        }
      }).catch((err: BusinessError) => {
        noteFailure('CloudUploadQueue', 'applySongMeta', err);
      });
    }, SONG_META_DEBOUNCE_MS);
  }

  queueCoverFileUpload(context: common.UIAbilityContext, rows: CoverFileRow[]): void {
    if (rows.length === 0) {
      return;
    }
    this.deps.setContext(context);
    this.pendingCoverFiles = rows;
    if (this.coverFileTimer !== 0) {
      clearTimeout(this.coverFileTimer);
    }
    this.coverFileTimer = setTimeout(() => {
      this.coverFileTimer = 0;
      const pending: CoverFileRow[] | undefined = this.pendingCoverFiles;
      this.pendingCoverFiles = undefined;
      if (pending === undefined) {
        return;
      }
      this.deps.applyCoverFiles(context, pending).then((changed: boolean) => {
        if (changed) {
          this.deps.requestSync(context, TABLE_SONG_COVERS);
        }
      }).catch((err: BusinessError) => {
        noteFailure('CloudUploadQueue', 'applyCoverFiles', err);
      });
    }, SONG_META_DEBOUNCE_MS);
  }

  queuePlaylistMemberUpload(context: common.UIAbilityContext, rows: PlaylistMemberRow[]): void {
    if (rows.length === 0) {
      return;
    }
    this.deps.setContext(context);
    const merged: Map<string, PlaylistMemberRow> = new Map<string, PlaylistMemberRow>();
    if (this.pendingPlaylistMembers !== undefined) {
      for (const row of this.pendingPlaylistMembers) {
        merged.set(row.id, row);
      }
    }
    for (const row of rows) {
      merged.set(row.id, row);
    }
    const pending: PlaylistMemberRow[] = [];
    merged.forEach((row: PlaylistMemberRow) => {
      pending.push(row);
    });
    this.pendingPlaylistMembers = pending;
    if (this.playlistMemberTimer !== 0) {
      clearTimeout(this.playlistMemberTimer);
    }
    this.playlistMemberTimer = setTimeout(() => {
      this.playlistMemberTimer = 0;
      const batch: PlaylistMemberRow[] | undefined = this.pendingPlaylistMembers;
      this.pendingPlaylistMembers = undefined;
      if (batch === undefined) {
        return;
      }
      this.deps.applyPlaylistMembers(context, batch).then((changed: boolean) => {
        if (changed) {
          this.deps.requestSync(context, TABLE_PLAYLIST_MEMBERS);
        }
      }).catch((err: BusinessError) => {
        noteFailure('CloudUploadQueue', 'applyPlaylistMembers', err);
      });
    }, CLOUD_SYNC_DEBOUNCE_MS);
  }

  dispose(): void {
    if (this.songMetaTimer !== 0) {
      clearTimeout(this.songMetaTimer);
      this.songMetaTimer = 0;
    }
    if (this.coverFileTimer !== 0) {
      clearTimeout(this.coverFileTimer);
      this.coverFileTimer = 0;
    }
    if (this.playlistMemberTimer !== 0) {
      clearTimeout(this.playlistMemberTimer);
      this.playlistMemberTimer = 0;
    }
    this.pendingSongMeta = undefined;
    this.pendingSongMetaFull = false;
    this.pendingSongMetaPartial = false;
    this.pendingCoverFiles = undefined;
    this.pendingPlaylistMembers = undefined;
  }
}
