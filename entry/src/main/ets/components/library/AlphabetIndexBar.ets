import { Theme } from '../../common/Theme';
import {
  ALPHABET_BAR_LEFT, ALPHABET_BAR_RADIUS, ALPHABET_BAR_RIGHT, ALPHABET_BAR_TOP, ALPHABET_BAR_WIDTH,
  ALPHABET_ITEM_SIZE
} from '../../common/library/LibraryConstants';

@ComponentV2
export struct AlphabetIndexBar {
  @Param letters: string[] = [];
  @Param selectedLetter: string = '';
  /** 悬浮页头高度：索引条整体下移，避免被页头遮挡。 */
  @Param topOffset: number = 0;
  @Param indexOnLeft: boolean = false;
  @Param indexInteractive: boolean = true;
  @Event onSelect: (letter: string) => void = () => {};
  @Event onIndexTouch: (event: TouchEvent) => void = () => {};
  /** 拖动期间只更新索引条自身，避免父页面整页重绘。 */
  @Local private currentIndex: number = 0;
  private touching: boolean = false;
  private lastEmittedIndex: number = -1;

  aboutToAppear(): void {
    this.syncSelectedIndex();
  }

  @Monitor('letters')
  onLettersChanged(mon?: IMonitor): void {
    if (!this.touching) {
      this.syncSelectedIndex();
    }
  }

  @Monitor('selectedLetter')
  onSelectedLetterChanged(mon?: IMonitor): void {
    if (!this.touching) {
      this.syncSelectedIndex();
    }
  }

  private syncSelectedIndex(): void {
    const index: number = this.letters.indexOf(this.selectedLetter);
    this.currentIndex = index >= 0 ? index : 0;
    this.lastEmittedIndex = index;
  }

  build() {
    AlphabetIndexer({
      arrayValue: this.letters,
      selected: this.currentIndex
    })
      .selected(this.currentIndex)
      .color(Theme.TEXT_3)
      .selectedColor(Theme.ACCENT)
      .popupColor(Theme.TEXT_1)
      .selectedBackgroundColor(Theme.ACCENT_LT_GLOW)
      .usingPopup(true)
      .alignStyle(this.indexOnLeft ? IndexerAlign.Left : IndexerAlign.Right)
      .itemSize(ALPHABET_ITEM_SIZE)
      .font({ size: Theme.F_AUX })
      .selectedFont({ size: Theme.F_AUX, weight: FontWeight.Bold })
      .onSelect((index: number) => {
        if (index < 0 || index >= this.letters.length || index === this.lastEmittedIndex) {
          return;
        }
        this.currentIndex = index;
        this.lastEmittedIndex = index;
        this.onSelect(this.letters[index]);
      })
      .onTouch((event: TouchEvent) => {
        if (event.type === TouchType.Down) {
          this.touching = true;
          this.lastEmittedIndex = -1;
        } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
          this.touching = false;
        }
        this.onIndexTouch(event);
      })
      .width(ALPHABET_BAR_WIDTH)
      .borderRadius(ALPHABET_BAR_RADIUS)
      .margin({
        top: ALPHABET_BAR_TOP + this.topOffset,
        left: this.indexOnLeft ? ALPHABET_BAR_LEFT : 0,
        right: this.indexOnLeft ? 0 : ALPHABET_BAR_RIGHT
      })
      .hitTestBehavior(this.indexInteractive ? HitTestMode.Default : HitTestMode.None)
      .accessibilityLevel(this.indexInteractive ? 'yes' : 'no')
  }
}
