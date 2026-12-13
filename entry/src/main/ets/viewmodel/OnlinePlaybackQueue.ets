import { Song } from '../model/Song';
import { PlayModeType } from '../model/PlayMode';

/** 在线播放队列：只保存在内存中，不进入本地曲库或持久化层。 */
export class OnlinePlaybackQueue {
  private songs: Song[] = [];
  private index: number = -1;
  /** 当前歌曲被移出列表后仍继续播放：保留引用并从 detachedAt 位置继续导航。 */
  private detachedCurrent: Song | undefined = undefined;
  private detachedAt: number = -1;

  setSongs(songs: Song[], startId: string): boolean {
    this.songs = songs.filter((song: Song): boolean => song.onlineOnly);
    this.index = -1;
    this.detachedCurrent = undefined;
    this.detachedAt = -1;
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
    this.detachedCurrent = undefined;
    this.detachedAt = -1;
  }

  count(): number {
    return this.songs.length;
  }

  current(): Song | undefined {
    if (this.detachedCurrent !== undefined) {
      return this.detachedCurrent;
    }
    if (this.index < 0 || this.index >= this.songs.length) {
      return undefined;
    }
    return this.songs[this.index];
  }

  currentIndex(): number {
    return this.detachedCurrent !== undefined ? this.detachedAt : this.index;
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
    this.detachedCurrent = undefined;
    this.detachedAt = -1;
    this.index = index;
    return this.songs[index];
  }

  /** 从在线队列移除一首；删除当前曲时仍保留播放，仅从列表脱离。 */
  remove(songId: string): boolean {
    const removeAt: number = this.indexOf(songId);
    if (removeAt < 0) {
      return false;
    }
    const removed: Song = this.songs[removeAt];
    const nextSongs: Song[] = this.songs.slice();
    nextSongs.splice(removeAt, 1);
    this.songs = nextSongs;
    if (this.detachedCurrent !== undefined) {
      if (removeAt < this.detachedAt) {
        this.detachedAt--;
      }
      return true;
    }
    if (removeAt === this.index) {
      this.detachedCurrent = removed;
      this.detachedAt = removeAt;
      return true;
    }
    if (removeAt < this.index) {
      this.index--;
    }
    return true;
  }

  all(): Song[] {
    return this.songs;
  }

  /** 预览前后歌曲；LIST 越界时回绕到另一端，其他模式返回 undefined。 */
  peek(step: number, mode: PlayModeType): Song | undefined {
    if (this.songs.length === 0) {
      return undefined;
    }
    let target: number;
    if (this.detachedCurrent !== undefined) {
      target = step > 0 ? this.detachedAt + step - 1 : this.detachedAt + step;
    } else {
      target = this.index + step;
    }
    if (target < 0 || target >= this.songs.length) {
      if (mode !== PlayModeType.LIST) {
        return undefined;
      }
      target = ((target % this.songs.length) + this.songs.length) % this.songs.length;
    }
    return this.songs[target];
  }

  /** 下一首；LIST 到末尾回绕到第一首，SEQUENCE 到末尾返回 undefined。 */
  next(mode: PlayModeType): Song | undefined {
    if (this.songs.length === 0) {
      return undefined;
    }
    if (mode === PlayModeType.SINGLE) {
      return this.current();
    }
    if (mode === PlayModeType.SHUFFLE) {
      this.detachedCurrent = undefined;
      this.detachedAt = -1;
      return this.randomOther();
    }
    if (this.detachedCurrent !== undefined) {
      let targetIndex: number = this.detachedAt;
      if (targetIndex >= this.songs.length) {
        if (mode !== PlayModeType.LIST) {
          return undefined;
        }
        targetIndex = 0;
      }
      if (targetIndex < 0) {
        return undefined;
      }
      const song: Song = this.songs[targetIndex];
      this.detachedCurrent = undefined;
      this.detachedAt = -1;
      this.index = targetIndex;
      return song;
    }
    if (this.index < 0) {
      return undefined;
    }
    if (this.index >= this.songs.length - 1) {
      if (mode !== PlayModeType.LIST) {
        return undefined;
      }
      this.index = 0;
      return this.current();
    }
    this.index++;
    return this.current();
  }

  /** 上一首；LIST 到队首回绕到最后一首，SEQUENCE 到队首返回 undefined。 */
  previous(mode: PlayModeType): Song | undefined {
    if (this.songs.length === 0) {
      return undefined;
    }
    if (mode === PlayModeType.SINGLE) {
      return this.current();
    }
    if (mode === PlayModeType.SHUFFLE) {
      this.detachedCurrent = undefined;
      this.detachedAt = -1;
      return this.randomOther();
    }
    if (this.detachedCurrent !== undefined) {
      let targetIndex: number = this.detachedAt - 1;
      if (targetIndex < 0) {
        if (mode !== PlayModeType.LIST) {
          return undefined;
        }
        targetIndex = this.songs.length - 1;
      }
      if (targetIndex >= this.songs.length) {
        return undefined;
      }
      const song: Song = this.songs[targetIndex];
      this.detachedCurrent = undefined;
      this.detachedAt = -1;
      this.index = targetIndex;
      return song;
    }
    if (this.index <= 0) {
      if (this.index < 0 || mode !== PlayModeType.LIST) {
        return undefined;
      }
      this.index = this.songs.length - 1;
      return this.current();
    }
    this.index--;
    return this.current();
  }

  private randomOther(): Song | undefined {
    if (this.songs.length === 0) {
      return undefined;
    }
    if (this.songs.length === 1) {
      this.index = 0;
      return this.songs[0];
    }
    let target: number = Math.floor(Math.random() * this.songs.length);
    if (target === this.index) {
      target = (target + 1) % this.songs.length;
    }
    this.index = target;
    return this.songs[target];
  }
}
