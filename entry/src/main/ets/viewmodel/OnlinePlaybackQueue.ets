import { Song } from '../model/Song';
import { PlayModeType } from '../model/PlayMode';

/** 在线播放队列：只保存在内存中，不进入本地曲库或持久化层。 */
export class OnlinePlaybackQueue {
  private songs: Song[] = [];
  private index: number = -1;

  setSongs(songs: Song[], startId: string): boolean {
    this.songs = songs.filter((song: Song): boolean => song.onlineOnly);
    this.index = -1;
    for (let i = 0; i < this.songs.length; i++) {
      if (this.songs[i].id === startId) {
        this.index = i;
        break;
      }
    }
    if (this.index < 0) {
      this.songs = [];
      return false;
    }
    return true;
  }

  clear(): void {
    this.songs = [];
    this.index = -1;
  }

  count(): number {
    return this.songs.length;
  }

  current(): Song | undefined {
    if (this.index < 0 || this.index >= this.songs.length) {
      return undefined;
    }
    return this.songs[this.index];
  }

  currentIndex(): number {
    return this.index;
  }

  indexOf(songId: string): number {
    for (let i = 0; i < this.songs.length; i++) {
      if (this.songs[i].id === songId) {
        return i;
      }
    }
    return -1;
  }

  setIndex(index: number): Song | undefined {
    if (index < 0 || index >= this.songs.length) {
      return undefined;
    }
    this.index = index;
    return this.songs[index];
  }

  all(): Song[] {
    return this.songs;
  }

  peek(step: number): Song | undefined {
    const target: number = this.index + step;
    if (target < 0 || target >= this.songs.length) {
      return undefined;
    }
    return this.songs[target];
  }

  /** 顺序/单曲/随机模式下的下一首；LIST 到末尾返回 undefined。 */
  next(mode: PlayModeType): Song | undefined {
    if (this.songs.length === 0) {
      return undefined;
    }
    if (mode === PlayModeType.SINGLE) {
      return this.current();
    }
    if (mode === PlayModeType.SHUFFLE) {
      return this.randomOther();
    }
    if (this.index < 0 || this.index >= this.songs.length - 1) {
      return undefined;
    }
    this.index++;
    return this.current();
  }

  previous(mode: PlayModeType): Song | undefined {
    if (this.songs.length === 0) {
      return undefined;
    }
    if (mode === PlayModeType.SINGLE) {
      return this.current();
    }
    if (mode === PlayModeType.SHUFFLE) {
      return this.randomOther();
    }
    if (this.index <= 0) {
      return undefined;
    }
    this.index--;
    return this.current();
  }

  private randomOther(): Song | undefined {
    if (this.songs.length === 1) {
      return this.current();
    }
    let target: number = this.index;
    while (target === this.index) {
      target = Math.floor(Math.random() * this.songs.length);
    }
    this.index = target;
    return this.current();
  }
}
