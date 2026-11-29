import { INDEX_JUMP_THROTTLE_MS } from '../../common/library/LibraryConstants';

const LETTER_UPDATE_THROTTLE_MS: number = 120;
const SCROLL_GUARD_RELEASE_MS: number = 420;

export interface IndexTouchHost {
  getActiveLetter: (mode: number) => string;
  setActiveLetter: (mode: number, letter: string) => void;
  applyJump: (mode: number, letter: string, detail: boolean) => void;
}

export class IndexTouchController {
  private host: IndexTouchHost = {
    getActiveLetter: (mode: number): string => '',
    setActiveLetter: (mode: number, letter: string): void => {
    },
    applyJump: (mode: number, letter: string, detail: boolean): void => {
    }
  };
  private touching: boolean = false;
  private scrollGuard: boolean = false;
  private guardTimer: number = -1;
  private pendingIndexMode: number = -1;
  private pendingIndexLetter: string = '';
  private pendingJumpMode: number = -1;
  private pendingJumpLetter: string = '';
  private pendingJumpDetail: boolean = false;
  private jumpTimer: number = -1;
  private lastLetterUpdateAt: number = 0;
  private letterUpdateTimer: number = -1;
  private pendingLetterMode: number = -1;
  private pendingLetter: string = '';

  bind(host: IndexTouchHost): void {
    this.host = host;
  }

  isTouching(): boolean {
    return this.touching;
  }

  isScrollGuarded(): boolean {
    return this.scrollGuard;
  }

  onTouch(event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      this.touching = true;
      this.scrollGuard = false;
      if (this.guardTimer >= 0) {
        clearTimeout(this.guardTimer);
        this.guardTimer = -1;
      }
      if (this.jumpTimer >= 0) {
        clearTimeout(this.jumpTimer);
        this.jumpTimer = -1;
      }
      this.pendingIndexMode = -1;
      this.pendingIndexLetter = '';
      this.pendingJumpMode = -1;
      this.pendingJumpLetter = '';
      this.pendingJumpDetail = false;
      return;
    }
    if (event.type !== TouchType.Up && event.type !== TouchType.Cancel) {
      return;
    }
    this.touching = false;
    this.scrollGuard = true;
    this.flushJump();
    this.commitPendingIndexLetter();
    if (this.guardTimer >= 0) {
      clearTimeout(this.guardTimer);
    }
    this.guardTimer = setTimeout(() => {
      this.scrollGuard = false;
      this.guardTimer = -1;
    }, SCROLL_GUARD_RELEASE_MS);
  }

  onSelect(mode: number, letter: string, detail: boolean): void {
    this.pendingIndexMode = mode;
    this.pendingIndexLetter = letter;
    if (!this.touching) {
      this.commitPendingIndexLetter();
      this.host.applyJump(mode, letter, detail);
      return;
    }
    this.scheduleJump(mode, letter, detail);
  }

  scheduleActiveLetter(mode: number, letter: string): void {
    if (mode < 0 || letter.length === 0 || letter === this.host.getActiveLetter(mode)) {
      return;
    }
    this.pendingLetterMode = mode;
    this.pendingLetter = letter;
    const elapsed: number = Date.now() - this.lastLetterUpdateAt;
    if (elapsed >= LETTER_UPDATE_THROTTLE_MS) {
      this.flushActiveLetter();
      return;
    }
    if (this.letterUpdateTimer >= 0) {
      return;
    }
    this.letterUpdateTimer = setTimeout(() => {
      this.letterUpdateTimer = -1;
      this.flushActiveLetter();
    }, LETTER_UPDATE_THROTTLE_MS - elapsed);
  }

  dispose(): void {
    if (this.guardTimer >= 0) {
      clearTimeout(this.guardTimer);
      this.guardTimer = -1;
    }
    if (this.jumpTimer >= 0) {
      clearTimeout(this.jumpTimer);
      this.jumpTimer = -1;
    }
    if (this.letterUpdateTimer >= 0) {
      clearTimeout(this.letterUpdateTimer);
      this.letterUpdateTimer = -1;
    }
  }

  private scheduleJump(mode: number, letter: string, detail: boolean): void {
    this.pendingJumpMode = mode;
    this.pendingJumpLetter = letter;
    this.pendingJumpDetail = detail;
    if (this.jumpTimer >= 0) {
      return;
    }
    this.jumpTimer = setTimeout(() => {
      this.jumpTimer = -1;
      this.flushJump();
    }, INDEX_JUMP_THROTTLE_MS);
  }

  private flushJump(): void {
    if (this.jumpTimer >= 0) {
      clearTimeout(this.jumpTimer);
      this.jumpTimer = -1;
    }
    const mode: number = this.pendingJumpMode;
    const letter: string = this.pendingJumpLetter;
    const detail: boolean = this.pendingJumpDetail;
    this.pendingJumpMode = -1;
    this.pendingJumpLetter = '';
    this.pendingJumpDetail = false;
    if (mode < 0 || letter.length === 0) {
      return;
    }
    this.host.applyJump(mode, letter, detail);
  }

  private commitPendingIndexLetter(): void {
    const mode: number = this.pendingIndexMode;
    const letter: string = this.pendingIndexLetter;
    this.pendingIndexMode = -1;
    this.pendingIndexLetter = '';
    if (mode < 0 || letter.length === 0 || letter === this.host.getActiveLetter(mode)) {
      return;
    }
    this.host.setActiveLetter(mode, letter);
  }

  private flushActiveLetter(): void {
    if (this.letterUpdateTimer >= 0) {
      clearTimeout(this.letterUpdateTimer);
      this.letterUpdateTimer = -1;
    }
    const mode: number = this.pendingLetterMode;
    const letter: string = this.pendingLetter;
    this.pendingLetterMode = -1;
    this.pendingLetter = '';
    if (mode < 0 || letter.length === 0 || letter === this.host.getActiveLetter(mode)) {
      return;
    }
    this.lastLetterUpdateAt = Date.now();
    this.host.setActiveLetter(mode, letter);
  }
}
