import { BusinessError } from '@kit.BasicServicesKit';
import { delay } from '../../common/Delay';
import { Logger } from '../../common/Logger';
import { Song } from '../../model/Song';
import { SongLibraryStore } from '../../service/storage/SongLibraryStore';
import { SongTrackNumberUpdate } from '../../service/storage/SongRepository';
import { AudioTagService } from '../../service/AudioTagService';

/** 每处理若干首让出主线程，避免回填阻塞列表滚动。 */
const YIELD_EVERY_SONGS: number = 4;

/**
 * 专辑二级页音轨号按需回填。
 *
 * 只在用户打开专辑时解析该专辑中尚未知音轨号的本地歌曲；
 * 解析结果批量写入 songs 表，并通过 libraryVersion 触发列表重新排序。
 */
export class TrackNumberController {
  private songStore: SongLibraryStore;
  private getSongs: () => Song[];
  private onLibraryChanged: () => void;
  private queue: Song[] = [];
  private queuedKeys: Set<string> = new Set<string>();
  private scannedKeys: Set<string> = new Set<string>();
  private running: boolean = false;

  constructor(songStore: SongLibraryStore, getSongs: () => Song[], onLibraryChanged: () => void) {
    this.songStore = songStore;
    this.getSongs = getSongs;
    this.onLibraryChanged = onLibraryChanged;
  }

  /** 把待解析歌曲加入队列；同一文件版本只处理一次。 */
  ensureForSongs(songs: Song[]): void {
    for (let i = 0; i < songs.length; i++) {
      const song: Song = songs[i];
      if (song.trackNo > 0 || song.cloudOnly || song.filePath.length === 0) {
        continue;
      }
      const key: string = this.scanKey(song);
      if (this.scannedKeys.has(key) || this.queuedKeys.has(key)) {
        continue;
      }
      this.queuedKeys.add(key);
      this.queue.push(song);
    }
    if (!this.running && this.queue.length > 0) {
      void this.drain();
    }
  }

  private scanKey(song: Song): string {
    return `${song.id}|${song.size}|${song.modifiedAt}`;
  }

  private async drain(): Promise<void> {
    this.running = true;
    const updates: SongTrackNumberUpdate[] = [];
    let processed: number = 0;
    try {
      while (this.queue.length > 0) {
        const song: Song | undefined = this.queue.shift();
        if (song === undefined) {
          break;
        }
        const key: string = this.scanKey(song);
        this.queuedKeys.delete(key);
        if (this.scannedKeys.has(key)) {
          continue;
        }
        this.scannedKeys.add(key);
        if (song.trackNo > 0 || song.cloudOnly || song.filePath.length === 0) {
          continue;
        }
        const trackNo: number = await AudioTagService.readTrackNumber(song.filePath);
        if (trackNo > 0) {
          song.trackNo = trackNo;
          const update: SongTrackNumberUpdate = new SongTrackNumberUpdate();
          update.id = song.id;
          update.trackNo = trackNo;
          updates.push(update);
        }
        processed++;
        if (processed % YIELD_EVERY_SONGS === 0) {
          await delay(0);
        }
      }
    } catch (err) {
      Logger.warn('TrackNo', `backfill failed: ${(err as BusinessError).message}`);
    } finally {
      this.running = false;
    }
    if (updates.length > 0) {
      if (!this.songStore.updateSongTrackNumbers(updates)) {
        this.songStore.saveSongs(this.getSongs());
      }
      this.onLibraryChanged();
    }
    if (this.queue.length > 0) {
      void this.drain();
    }
  }
}
