import { Song } from '../../model/Song';
import { MusicFolderSyncResult, MusicFolderSyncSnapshot } from '../../common/MusicFolderSyncResult';
import { ScannedAudio } from '../../service/MusicFolderService';

/** 单次 syncOneMusicFolder 的跨阶段状态（扫描 → 导入/更新/移动 → 删除判定 → 结果）；普通类，不可观察。 */
export class MusicFolderSyncRun {
  readonly uri: string;
  readonly deferDeletion: boolean;
  readonly snapshot: MusicFolderSyncSnapshot | undefined;
  readonly session: number;
  readonly result: MusicFolderSyncResult;

  scanned: ScannedAudio[] = [];
  folderKey: string = '';
  songsAtStart: Song[] = [];
  /** 扫描路径键；批量同步时与 snapshot 共享同一个 Set。 */
  readonly scannedKeys: Set<string> = new Set<string>();

  readonly added: Song[] = [];
  readonly removedIds: string[] = [];
  readonly removedSongs: Song[] = [];
  readonly refreshedById: Map<string, Song> = new Map<string, Song>();
  readonly movedById: Map<string, Song> = new Map<string, Song>();
  readonly claimedMovedIds: Set<string> = new Set<string>();
  readonly processedKeys: Set<string> = new Set<string>();
  readonly blockedSeen: Set<string> = new Set<string>();
  skipped: number = 0;
  updated: number = 0;
  moved: number = 0;
  failed: number = 0;
  lyricsImported: number = 0;
  removed: number = 0;
  hashesDirty: boolean = false;
  coversChanged: boolean = false;
  /** 已激活过的来源文件夹，避免跨文件夹存在性判断反复申请权限。 */
  readonly activatedFolders: Set<string> = new Set<string>();

  // 稳定的文件身份索引，用于匹配扫描结果
  readonly existingByKey: Map<string, Song> = new Map<string, Song>();
  readonly existingByHash: Map<string, Song> = new Map<string, Song>();
  readonly bySize: Map<number, Song[]> = new Map<number, Song[]>();
  readonly missingByStats: Map<string, Song[]> = new Map<string, Song[]>();
  /** 本文件夹中扫描不到的歌曲：内容命中时优先按改名/移动处理，保留其 id。 */
  readonly folderMissing: Song[] = [];

  constructor(uri: string, deferDeletion: boolean, snapshot: MusicFolderSyncSnapshot | undefined,
    session: number, result: MusicFolderSyncResult) {
    this.uri = uri;
    this.deferDeletion = deferDeletion;
    this.snapshot = snapshot;
    this.session = session;
    this.result = result;
  }
}
