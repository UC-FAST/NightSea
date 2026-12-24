import { Song } from '../../model/Song';
import { PlayModeType } from '../../model/PlayMode';
import { PlaybackQueue } from '../PlaybackQueue';
import { LibraryShuffle, pickShuffleStartIndex } from '../LibraryShuffle';

export const PREVIOUS_RESTART_THRESHOLD_MS: number = 10000;
/** 多步预览的最大步数上限，防异常偏移量长时间循环。 */
const PEEK_RELATIVE_STEP_CAP: number = 10000;

export interface PlaybackNavigatorHost {
  getSongs: () => Song[];
  getCurrentIndex: () => number;
  getPlayMode: () => PlayModeType;
  getPositionMs: () => number;
  indexOfId: (id: string) => number;
  getQueueSignature: () => string;
  bumpQueueVersion: () => void;
  playIndex: (index: number) => void;
  seekTo: (positionMs: number) => void;
  isBlocklisted: (id: string) => boolean;
}

/** 播放导航：队列优先、随机步进、上一首/下一首与预览。*/
export class PlaybackNavigator {
  private host: PlaybackNavigatorHost;
  private queue: PlaybackQueue;
  private libraryShuffle: LibraryShuffle;

  constructor(host: PlaybackNavigatorHost, queue: PlaybackQueue,
    libraryShuffle: LibraryShuffle) {
    this.host = host;
    this.queue = queue;
    this.libraryShuffle = libraryShuffle;
  }

  /** 首次播放起始下标：随机模式随机选可播歌曲，其他模式保持从 0 开始。 */
  firstPlayIndex(): number {
    const songs: Song[] = this.host.getSongs();
    if (songs.length === 0) {
      return -1;
    }
    if (this.host.getPlayMode() !== PlayModeType.SHUFFLE) {
      return 0;
    }
    const isPlayableSong = (id: string): boolean => {
      const index: number = this.host.indexOfId(id);
      return index >= 0 && index < songs.length && !this.host.isBlocklisted(id) && !songs[index].cloudOnly;
    };
    if (this.queue.ids.length > 0) {
      const id: string | undefined = this.queue.nextShuffleId(1, '', this.host.getQueueSignature(),
        isPlayableSong);
      if (id !== undefined) {
        return this.host.indexOfId(id);
      }
      return -1;
    }
    const playable: boolean[] = [];
    for (let i = 0; i < songs.length; i++) {
      playable.push(!this.host.isBlocklisted(songs[i].id) && !songs[i].cloudOnly);
    }
    return pickShuffleStartIndex(playable, Math.random());
  }

  nextTrack(): void {
    const songs: Song[] = this.host.getSongs();
    if (songs.length === 0) {
      return;
    }
    if (this.queue.ids.length === 0) {
      this.releaseClearedQueueFlag();
    }
    if (this.queue.ids.length > 0) {
      this.playQueueStep(1);
      return;
    }
    if (this.host.getPlayMode() === PlayModeType.SHUFFLE) {
      this.playShuffle(1);
      return;
    }
    let index: number = this.host.getCurrentIndex() + 1;
    if (index >= songs.length) {
      index = 0;
    }
    this.host.playIndex(this.nextPlayableIndex(index, 1));
  }

  /** 强制切到上一首；用于滑动切歌，不按播放进度回到开头。*/
  previousTrack(): void {
    const songs: Song[] = this.host.getSongs();
    if (songs.length === 0) {
      return;
    }
    if (this.queue.ids.length === 0) {
      this.releaseClearedQueueFlag();
    }
    if (this.queue.ids.length > 0) {
      this.playQueueStep(-1);
      return;
    }
    if (this.host.getPlayMode() === PlayModeType.SHUFFLE) {
      this.playShuffle(-1);
      return;
    }
    let index: number = this.host.getCurrentIndex() - 1;
    if (index < 0) {
      index = this.host.getPlayMode() === PlayModeType.SEQUENCE ? 0 : songs.length - 1;
    }
    this.host.playIndex(this.nextPlayableIndex(index, -1));
  }

  previousOrRestart(): void {
    const songs: Song[] = this.host.getSongs();
    if (songs.length === 0) {
      return;
    }
    if (this.host.getPositionMs() > PREVIOUS_RESTART_THRESHOLD_MS) {
      this.host.seekTo(0);
      return;
    }
    this.previousTrack();
  }

  /** 预览下一首，不改变当前播放、队列或随机游标。*/
  peekNextSong(): Song | undefined {
    return this.peekRelativeSong(1);
  }

  /** 预览上一首，不改变当前播放、队列或随机游标。*/
  peekPreviousSong(): Song | undefined {
    return this.peekRelativeSong(-1);
  }

  /**
   * 预览相对当前歌曲 step 步的可播歌曲（0=当前曲，+k=后 k 首，-k=前 k 首），
   * 不改变当前播放、队列或随机游标；顺序/队列边界按单步导航规则钳制或返回 undefined。
   */
  peekRelativeSong(step: number): Song | undefined {
    const songs: Song[] = this.host.getSongs();
    if (songs.length === 0 || !Number.isFinite(step)) {
      return undefined;
    }
    const count: number = Math.trunc(step);
    if (count === 0) {
      const currentIndex: number = this.host.getCurrentIndex();
      return currentIndex >= 0 && currentIndex < songs.length ? songs[currentIndex] : undefined;
    }
    const dir: number = count > 0 ? 1 : -1;
    const steps: number = Math.min(Math.abs(count), PEEK_RELATIVE_STEP_CAP);
    if (this.queue.ids.length > 0) {
      return this.peekQueueRelativeSong(dir, steps);
    }
    if (this.host.getPlayMode() === PlayModeType.SHUFFLE) {
      this.libraryShuffle.ensure(songs.length, this.host.getCurrentIndex());
      const index: number = this.libraryShuffle.peekRelativeIndex(this.host.getCurrentIndex(), dir * steps,
        songs.length, (candidate: number): boolean => {
          const song: Song | undefined = songs[candidate];
          return song !== undefined && !this.host.isBlocklisted(song.id) && !song.cloudOnly;
        });
      return index >= 0 && index < songs.length ? songs[index] : undefined;
    }
    return this.peekLibraryRelativeSong(dir, steps);
  }

  /** 队列内逐首前进/后退；返回 undefined 或钳制到同一首（顺序模式队首后退）时停止。 */
  private peekQueueRelativeSong(dir: number, steps: number): Song | undefined {
    const songs: Song[] = this.host.getSongs();
    const currentIndex: number = this.host.getCurrentIndex();
    let cursorId: string = currentIndex >= 0 && currentIndex < songs.length
      ? songs[currentIndex].id : '';
    const mode: PlayModeType = this.host.getPlayMode();
    const shuffle: boolean = mode === PlayModeType.SHUFFLE;
    const sequenceMode: boolean = mode === PlayModeType.SEQUENCE;
    const isPlayable = (id: string): boolean => {
      const target: number = this.host.indexOfId(id);
      if (target < 0) {
        return false;
      }
      if (shuffle && this.host.isBlocklisted(id)) {
        return false;
      }
      return !songs[target].cloudOnly;
    };
    let resultId: string = '';
    for (let i = 0; i < steps; i++) {
      const nextId: string | undefined = shuffle
        ? this.queue.nextShuffleId(dir, cursorId, this.host.getQueueSignature(), isPlayable)
        : this.queue.nextId(dir, cursorId, sequenceMode, isPlayable);
      if (nextId === undefined) {
        return undefined;
      }
      resultId = nextId;
      if (nextId === cursorId) {
        break;
      }
      cursorId = nextId;
    }
    const target: number = this.host.indexOfId(resultId);
    return target >= 0 ? songs[target] : undefined;
  }

  /** 曲库顺序模式逐首前进/后退，规则与 nextTrack/previousTrack 单步一致。 */
  private peekLibraryRelativeSong(dir: number, steps: number): Song | undefined {
    const songs: Song[] = this.host.getSongs();
    if (songs.length === 0) {
      return undefined;
    }
    const sequenceMode: boolean = this.host.getPlayMode() === PlayModeType.SEQUENCE;
    let cursor: number = this.host.getCurrentIndex();
    if (cursor < 0 || cursor >= songs.length) {
      cursor = dir > 0 ? songs.length - 1 : 0;
    }
    for (let i = 0; i < steps; i++) {
      const next: number = this.singleStepPlayableIndex(cursor, dir, songs.length, sequenceMode);
      if (next < 0) {
        return undefined;
      }
      if (next === cursor) {
        break;
      }
      cursor = next;
    }
    return songs[cursor];
  }

  private singleStepPlayableIndex(cursor: number, dir: number, total: number,
    sequenceMode: boolean): number {
    let start: number = cursor + dir;
    if (start >= total) {
      start = 0;
    } else if (start < 0) {
      start = sequenceMode ? 0 : total - 1;
    }
    return this.nextPlayableIndex(start, dir);
  }

  /** 用户清空队列后回落到音乐库顺序时，让队列面板显示真实顺序。*/
  private releaseClearedQueueFlag(): void {
    if (this.queue.releaseCleared()) {
      this.host.bumpQueueVersion();
    }
  }

  nextPlayableIndex(index: number, step: number): number {
    const songs: Song[] = this.host.getSongs();
    if (songs.length === 0) {
      return -1;
    }
    let cursor: number = index >= 0 && index < songs.length ? index : 0;
    for (let i = 0; i < songs.length; i++) {
      const song: Song | undefined = songs[cursor];
      if (song !== undefined && !this.host.isBlocklisted(song.id) && !song.cloudOnly) {
        return cursor;
      }
      cursor += step;
      if (cursor >= songs.length) {
        cursor = 0;
      }
      else if (cursor < 0) {
        cursor = songs.length - 1;
      }
    }
    return -1;
  }

  /** 在歌单队列内前后切换；跳过已被删除/屏蔽的歌曲。*/
  playQueueStep(step: number): void {
    const songs: Song[] = this.host.getSongs();
    if (this.queue.ids.length === 0) {
      return;
    }
    const currentIndex: number = this.host.getCurrentIndex();
    const currentId: string = currentIndex >= 0 && currentIndex < songs.length
      ? songs[currentIndex].id : '';
    const isPlayable = (id: string): boolean => {
      const target: number = this.host.indexOfId(id);
      return target >= 0 && !songs[target].cloudOnly;
    };
    if (this.host.getPlayMode() === PlayModeType.SHUFFLE) {
      const id: string | undefined = this.queue.nextShuffleId(step, currentId, this.host.getQueueSignature(),
        (id: string): boolean => isPlayable(id) && !this.host.isBlocklisted(id));
      if (id !== undefined) {
        this.host.playIndex(this.host.indexOfId(id));
      }
      return;
    }
    const id: string | undefined =
      this.queue.nextId(step, currentId, this.host.getPlayMode() === PlayModeType.SEQUENCE, isPlayable);
    if (id !== undefined) {
      this.host.playIndex(this.host.indexOfId(id));
    }
  }

  private playShuffle(step: number): void {
    const songs: Song[] = this.host.getSongs();
    if (songs.length === 0) {
      return;
    }
    const index: number = this.libraryShuffle.stepIndex(step, songs.length, this.host.getCurrentIndex(),
      (index: number): boolean => {
        const candidate: Song | undefined = songs[index];
        return candidate !== undefined && !this.host.isBlocklisted(candidate.id) && !candidate.cloudOnly;
      });
    if (index >= 0) {
      this.host.playIndex(index);
    }
  }
}
