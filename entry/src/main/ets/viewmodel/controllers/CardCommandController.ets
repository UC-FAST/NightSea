import { Song } from '../../model/Song';

/** 桌面卡片命令：未初始化时排队，初始化后按顺序执行。 */
export class CardCommandController {
  private initializedFn: () => boolean;
  private previousFn: () => void;
  private nextFn: () => void;
  private toggleFn: () => void;
  private currentSongFn: () => Song | undefined;
  private toggleFavoriteFn: (id: string) => void;
  private desktopLyricEnabledFn: () => boolean;
  private setDesktopLyricEnabledFn: (enabled: boolean) => void;
  private cycleLoopModeFn: () => void;
  private pending: string[] = [];

  constructor(initializedFn: () => boolean,
    previousFn: () => void,
    nextFn: () => void,
    toggleFn: () => void,
    currentSongFn: () => Song | undefined,
    toggleFavoriteFn: (id: string) => void,
    desktopLyricEnabledFn: () => boolean,
    setDesktopLyricEnabledFn: (enabled: boolean) => void,
    cycleLoopModeFn: () => void) {
    this.initializedFn = initializedFn;
    this.previousFn = previousFn;
    this.nextFn = nextFn;
    this.toggleFn = toggleFn;
    this.currentSongFn = currentSongFn;
    this.toggleFavoriteFn = toggleFavoriteFn;
    this.desktopLyricEnabledFn = desktopLyricEnabledFn;
    this.setDesktopLyricEnabledFn = setDesktopLyricEnabledFn;
    this.cycleLoopModeFn = cycleLoopModeFn;
  }

  handle(command: string): void {
    if (!this.initializedFn()) {
      this.pending.push(command);
      return;
    }
    this.execute(command);
  }

  flush(): void {
    if (this.pending.length === 0) {
      return;
    }
    const pending: string[] = this.pending;
    this.pending = [];
    for (let i = 0; i < pending.length; i++) {
      this.execute(pending[i]);
    }
  }

  private execute(command: string): void {
    if (command === 'previous') {
      this.previousFn();
      return;
    }
    if (command === 'next') {
      this.nextFn();
      return;
    }
    if (command === 'toggle') {
      this.toggleFn();
      return;
    }
    if (command === 'favorite') {
      const song: Song | undefined = this.currentSongFn();
      if (song !== undefined) {
        this.toggleFavoriteFn(song.id);
      }
      return;
    }
    if (command === 'desktopLyric') {
      this.setDesktopLyricEnabledFn(!this.desktopLyricEnabledFn());
      return;
    }
    if (command === 'cycleLoop') {
      this.cycleLoopModeFn();
    }
  }
}
