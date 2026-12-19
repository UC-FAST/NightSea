import { Theme } from '../../common/Theme';
import { Icon } from '../../common/Icons';

const GLYPH_TRAILING_GAP: number = 12;
const SYMBOL_SWAP_OUT_MS: number = 90;
const SYMBOL_SWAP_IN_MS: number = 150;
const SYMBOL_SWAP_OUT_SCALE: number = 0.76;
const SYMBOL_FLIP_MS: number = 180;

/** 设置行左侧图标（本地图标或系统 Symbol）。 */
@ComponentV2
export struct SettingGlyph {
  @Param name: string = '';
  @Param symbol: Resource | undefined = undefined;
  /** true 时符号横向镜像（右手图标）。 */
  @Param symbolFlipX: boolean = false;
  /** 状态切换触发器：数值变化时即使目标图标不变也重放一次过渡动画。 */
  @Param transitionKey: number = 0;

  /** 实际显示的 Symbol：symbol 切换时先淡出旧图标，再替换并淡入新图标。 */
  @Local private shownSymbol: Resource | undefined = undefined;
  @Local private symbolOpacity: number = 1;
  @Local private symbolScale: number = 1;
  @Local private symbolFlipScale: number = 1;
  private targetSymbolId: number = -1;
  private targetFlipX: boolean = false;
  private seenTransitionKey: number = 0;
  private swapToken: number = 0;
  private swapTimer: number = -1;
  private pendingTransitionTimer: number = -1;

  aboutToAppear(): void {
    this.shownSymbol = this.symbol;
    this.targetSymbolId = this.symbolIdOf(this.symbol);
    this.targetFlipX = this.symbolFlipX;
    this.symbolFlipScale = this.flipScaleOf(this.symbolFlipX);
    this.seenTransitionKey = this.transitionKey;
  }

  aboutToDisappear(): void {
    if (this.pendingTransitionTimer >= 0) {
      clearTimeout(this.pendingTransitionTimer);
      this.pendingTransitionTimer = -1;
    }
    this.cancelSymbolSwap();
  }

  private cancelSymbolSwap(): void {
    this.swapToken++;
    if (this.swapTimer >= 0) {
      clearTimeout(this.swapTimer);
      this.swapTimer = -1;
    }
  }

  private symbolIdOf(symbol: Resource | undefined): number {
    return symbol === undefined ? -1 : symbol.id;
  }

  private flipScaleOf(flipX: boolean): number {
    return flipX ? -1 : 1;
  }

  @Monitor('symbol', 'symbolFlipX', 'transitionKey')
  private onSymbolChanged(): void {
    if (this.pendingTransitionTimer >= 0) {
      clearTimeout(this.pendingTransitionTimer);
    }
    this.pendingTransitionTimer = setTimeout(() => {
      this.pendingTransitionTimer = -1;
      this.applyGlyphTransition();
    }, 0);
  }

  private applyGlyphTransition(): void {
    const nextId: number = this.symbolIdOf(this.symbol);
    const glyphChanged: boolean = nextId !== this.targetSymbolId || this.symbolFlipX !== this.targetFlipX;
    const pulseRequested: boolean = this.transitionKey !== this.seenTransitionKey;
    this.seenTransitionKey = this.transitionKey;
    if (!glyphChanged && !pulseRequested) {
      return;
    }
    this.cancelSymbolSwap();
    const token: number = this.swapToken;
    this.targetSymbolId = nextId;
    this.targetFlipX = this.symbolFlipX;
    if (this.symbol === undefined || this.shownSymbol === undefined) {
      this.symbolOpacity = 1;
      this.symbolScale = 1;
      this.symbolFlipScale = this.flipScaleOf(this.symbolFlipX);
      this.shownSymbol = this.symbol;
      return;
    }
    if (glyphChanged && this.symbolIdOf(this.shownSymbol) === nextId) {
      this.shownSymbol = this.symbol;
      this.getUIContext().animateTo({
        duration: SYMBOL_FLIP_MS,
        curve: Theme.EASE
      }, () => {
        this.symbolFlipScale = this.flipScaleOf(this.symbolFlipX);
        this.symbolOpacity = 1;
        this.symbolScale = 1;
      });
      return;
    }
    this.getUIContext().animateTo({
      duration: SYMBOL_SWAP_OUT_MS,
      curve: Theme.EASE
    }, () => {
      this.symbolOpacity = 0;
      this.symbolScale = SYMBOL_SWAP_OUT_SCALE;
    });
    this.swapTimer = setTimeout(() => {
      this.swapTimer = -1;
      if (token !== this.swapToken) {
        return;
      }
      this.shownSymbol = this.symbol;
      this.symbolFlipScale = this.flipScaleOf(this.symbolFlipX);
      this.getUIContext().animateTo({
        duration: SYMBOL_SWAP_IN_MS,
        curve: Theme.EASE
      }, () => {
        this.symbolOpacity = 1;
        this.symbolScale = 1;
      });
    }, SYMBOL_SWAP_OUT_MS);
  }

  build() {
    if (this.shownSymbol !== undefined) {
      SymbolGlyph(this.shownSymbol)
        .fontSize(`${Theme.ICON_SIZE_DEFAULT}vp`)
        .fontColor([Theme.TEXT_2])
        .width(Theme.ICON_SIZE_DEFAULT)
        .height(Theme.ICON_SIZE_DEFAULT)
        .opacity(this.symbolOpacity)
        .scale({ x: this.symbolScale * this.symbolFlipScale, y: this.symbolScale })
        .margin({ right: GLYPH_TRAILING_GAP })
        .accessibilityLevel('no')
    } else {
      Icon({
        name: this.name,
        iconSize: Theme.ICON_SIZE_DEFAULT,
        color: Theme.TEXT_2,
        strokeWidth: Theme.ICON_STROKE_THIN
      })
        .margin({ right: GLYPH_TRAILING_GAP })
        .accessibilityLevel('no')
    }
  }
}
