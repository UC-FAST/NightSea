import { Theme } from '../../common/Theme';
import {
  ALPHABET_BAR_LEFT, ALPHABET_BAR_RIGHT, ALPHABET_BAR_WIDTH, INDEX_SLIDE_MS, INDEX_SLIDE_SETTLE_MS
} from '../../common/library/LibraryConstants';
import { indexOffScreenOffset } from '../../common/library/AlphabetIndexGeometry';
import { AlphabetIndexBar } from './AlphabetIndexBar';

const LEFT_INDEX_TRANSITION: TransitionEffect =
  TransitionEffect.translate({ x: indexOffScreenOffset(true) })
    .combine(TransitionEffect.OPACITY)
    .animation({ duration: INDEX_SLIDE_MS, curve: Theme.EASE });

const RIGHT_INDEX_TRANSITION: TransitionEffect =
  TransitionEffect.translate({ x: indexOffScreenOffset(false) })
    .combine(TransitionEffect.OPACITY)
    .animation({ duration: INDEX_SLIDE_MS, curve: Theme.EASE });

const enteredIndexContexts: Set<string> = new Set<string>();

@ComponentV2
export struct AlphabetIndexHost {
  @Param targetOnLeft: boolean = false;
  @Param contextKey: string = 'root';
  @Param letters: string[] = [];
  @Param selectedLetter: string = '';
  @Param topOffset: number = 0;
  @Event onSelect: (letter: string) => void = () => {};
  @Event onIndexTouch: (event: TouchEvent) => void = () => {};
  @Event onDisplaySideChange: (onLeft: boolean) => void = () => {};

  @Local private displayOnLeft: boolean = false;
  @Local private showLeft: boolean = false;
  @Local private showRight: boolean = false;
  @Local private switching: boolean = false;
  @Local private playEntrance: boolean = true;
  private switchTimer: number = -1;
  private token: number = 0;

  aboutToAppear(): void {
    this.displayOnLeft = this.targetOnLeft;
    if (enteredIndexContexts.has(this.contextKey)) {
      this.playEntrance = false;
      this.showLeft = this.displayOnLeft;
      this.showRight = !this.displayOnLeft;
      this.switching = false;
    }
  }

  aboutToDisappear(): void {
    this.token++;
    this.switching = false;
    if (this.switchTimer >= 0) {
      clearTimeout(this.switchTimer);
      this.switchTimer = -1;
    }
  }

  @Monitor('targetOnLeft')
  onTargetChanged(): void {
    if (this.switching || this.targetOnLeft === this.displayOnLeft) {
      return;
    }
    this.startSwitch(this.targetOnLeft);
  }

  private onHostAppear(): void {
    if (this.showLeft || this.showRight) {
      this.playEntrance = true;
      return;
    }
    this.showLeft = this.displayOnLeft;
    this.showRight = !this.displayOnLeft;
    if (enteredIndexContexts.has(this.contextKey)) {
      this.switching = false;
      return;
    }
    enteredIndexContexts.add(this.contextKey);
    this.switching = true;
    this.scheduleSettle(++this.token);
  }

  private scheduleSettle(token: number): void {
    this.switchTimer = setTimeout(() => {
      if (token !== this.token) {
        return;
      }
      this.switchTimer = -1;
      this.switching = false;
      if (this.targetOnLeft !== this.displayOnLeft) {
        this.startSwitch(this.targetOnLeft);
      }
    }, INDEX_SLIDE_MS + INDEX_SLIDE_SETTLE_MS);
  }

  private startSwitch(target: boolean): void {
    if (this.switching || target === this.displayOnLeft) {
      return;
    }
    this.switching = true;
    this.displayOnLeft = target;
    this.onDisplaySideChange(target);
    this.showLeft = target;
    this.showRight = !target;
    this.scheduleSettle(++this.token);
  }

  build() {
    Stack() {
      Column() {
        if (this.showLeft) {
          Column() {
            AlphabetIndexBar({
              letters: this.letters,
              selectedLetter: this.selectedLetter,
              topOffset: this.topOffset,
              indexOnLeft: true,
              indexInteractive: !this.switching,
              onSelect: (letter: string) => {
                this.onSelect(letter);
              },
              onIndexTouch: (event: TouchEvent) => {
                this.onIndexTouch(event);
              }
            })
          }
          .width(ALPHABET_BAR_WIDTH + ALPHABET_BAR_LEFT)
          .transition(this.playEntrance ? LEFT_INDEX_TRANSITION : TransitionEffect.IDENTITY)
          .hitTestBehavior(HitTestMode.Transparent)
        }
      }
      .width(ALPHABET_BAR_WIDTH + ALPHABET_BAR_LEFT)
      .position({ left: 0, top: 0 })
      .hitTestBehavior(HitTestMode.Transparent)

      Column() {
        if (this.showRight) {
          Column() {
            AlphabetIndexBar({
              letters: this.letters,
              selectedLetter: this.selectedLetter,
              topOffset: this.topOffset,
              indexOnLeft: false,
              indexInteractive: !this.switching,
              onSelect: (letter: string) => {
                this.onSelect(letter);
              },
              onIndexTouch: (event: TouchEvent) => {
                this.onIndexTouch(event);
              }
            })
          }
          .width(ALPHABET_BAR_WIDTH + ALPHABET_BAR_RIGHT)
          .transition(this.playEntrance ? RIGHT_INDEX_TRANSITION : TransitionEffect.IDENTITY)
          .hitTestBehavior(HitTestMode.Transparent)
        }
      }
      .width(ALPHABET_BAR_WIDTH + ALPHABET_BAR_RIGHT)
      .position({ right: 0, top: 0 })
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
    .onAppear(() => {
      this.onHostAppear();
    })
  }
}
