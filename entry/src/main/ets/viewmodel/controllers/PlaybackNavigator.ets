import { Song } from '../../model/Song';
import { PlayModeType } from '../../model/PlayMode';
import { PlaybackQueue } from '../PlaybackQueue';
import { LibraryShuffle, pickShuffleStartIndex } from '../LibraryShuffle';

export const PREVIOUS_RESTART_THRESHOLD_MS: number = 10000;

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

  private peekRelativeSong(step: number): Song | undefined {
    const songs: Song[] = this.host.getSongs();
    if (songs.length === 0) {
      return undefined;
    }
    if (this.queue.ids.length > 0) {
      if (this.host.getPlayMode() === PlayModeType.SHUFFLE) {
        return this.peekQueueShuffleSong(step);
      }
      return this.peekQueueSong(step);
    }
    if (this.host.getPlayMode() === PlayModeType.SHUFFLE) {
      this.libraryShuffle.ensure(songs.length, this.host.getCurrentIndex());
      return this.peekShuffleSong(step);
    }
    let start: number = this.host.getCurrentIndex() + step;
    if (start >= songs.length) {
      start = 0;
    }
    if (start < 0) {
      start = this.host.getPlayMode() === PlayModeType.SEQUENCE ? 0 : songs.length - 1;
    }
    const index: number = this.nextPlayableIndex(start, step);
    return index >= 0 ? songs[index] : undefined;
  }

  private peekQueueSong(step: number): Song | undefined {
    const songs: Song[] = this.host.getSongs();
    const currentIndex: number = this.host.getCurrentIndex();
    const currentId: string = currentIndex >= 0 && currentIndex < songs.length
      ? songs[currentIndex].id : '';
    const isPlayable = (id: string): boolean => {
      const target: number = this.host.indexOfId(id);
      return target >= 0 && !songs[target].cloudOnly;
    };
    const id: string | undefined =
      this.queue.nextId(step, currentId, this.host.getPlayMode() === PlayModeType.SEQUENCE, isPlayable);
    if (id === undefined) {
      return undefined;
    }
    const target: number = this.host.indexOfId(id);
    return target >= 0 ? songs[target] : undefined;
  }

  private peekQueueShuffleSong(step: number): Song | undefined {
    const songs: Song[] = this.host.getSongs();
    const currentIndex: number = this.host.getCurrentIndex();
    const currentId: string = currentIndex >= 0 && currentIndex < songs.length
      ? songs[currentIndex].id : '';
    const isPlayable = (id: string): boolean => {
      const target: number = this.host.indexOfId(id);
      return target >= 0 && !this.host.isBlocklisted(id) && !songs[target].cloudOnly;
    };
    const id: string | undefined =
      this.queue.nextShuffleId(step, currentId, this.host.getQueueSignature(), isPlayable);
    if (id === undefined) {
      return undefined;
    }
    const target: number = this.host.indexOfId(id);
    return target >= 0 ? songs[target] : undefined;
  }

  private peekShuffleSong(step: number): Song | undefined {
    const songs: Song[] = this.host.getSongs();
    const index: number = this.libraryShuffle.peekIndex(step, songs.length, this.host.getCurrentIndex(),
      (index: number): boolean => {
        const candidate: Song | undefined = songs[index];
        return candidate !== undefined && !this.host.isBlocklisted(candidate.id) && !candidate.cloudOnly;
      });
    return index >= 0 ? songs[index] : undefined;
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
