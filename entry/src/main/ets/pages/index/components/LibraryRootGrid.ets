import { Theme } from '../../../common/Theme';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { GripState, gripState } from '../../../viewmodel/GripState';
import { GridSurface } from '../../../components/GridSurface';
import { AlphabetIndexHost } from '../../../components/library/AlphabetIndexHost';
import { GRID_GAP, GRID_ROW_GAP, INDEX_SLIDE_MS } from '../../../common/library/LibraryConstants';

@ComponentV2
export struct LibraryRootGrid {
  @Require @Param vm: PlayerViewModel;
  @Param scroller: ListScroller = new ListScroller();
  @Param restoreIndex: number = 0;
  @Param layoutVersion: number = 0;
  @Param topInset: number = 0;
  @Param paddingRight: number = Theme.PAGE_PADDING;
  @Param indexListGap: number = 0;
  @Param columnsTemplate: string = '1fr';
  @Param contentEndOffset: number = 0;
  @Param letters: string[] = [];
  @Param contextKey: string = 'root';
  @Param selectedLetter: string = '';
  @Param listRowsLayout: boolean = true;
  @Param contentOpacity: number = 1;
  @Param blockTouches: boolean = false;
  @Param refreshing: boolean = false;
  @Param showRefreshIndicator: boolean = false;
  @Event onRefresh: () => void = () => {
  };
  @Event onScrollIndex: (first: number, last: number) => void = () => {
  };
  @Event onIndexSelect: (letter: string) => void = () => {
  };
  @Event onIndexTouch: (event: TouchEvent) => void = () => {
  };
  @BuilderParam content: () => void = this.EmptyContent;
  @Local private grip: GripState = gripState;
  @Local private indexDisplayOnLeft: boolean = gripState.isLeft();

  @Builder
  EmptyContent() {
  }

  @Monitor('grip.holdingSide')
  onGripSideChanged(): void {
    if (!this.indexBarVisible()) {
      this.indexDisplayOnLeft = this.grip.isLeft();
    }
  }

  private indexBarVisible(): boolean {
    return this.letters.length > 0;
  }

  private reserveIndexSpace(): boolean {
    return this.letters.length > 0;
  }

  private indexSidePadding(): number {
    return this.paddingRight + (this.reserveIndexSpace() ? this.indexListGap : 0);
  }

  build() {
    Stack({ alignContent: this.indexDisplayOnLeft ? Alignment.TopStart : Alignment.TopEnd }) {
      Stack() {
        GridSurface({
          scroller: this.scroller,
          restoreIndex: this.restoreIndex,
          layoutVersion: this.layoutVersion,
          pullToRefresh: true,
          paddingTop: 0,
          paddingAnimationMs: this.indexBarVisible() ? INDEX_SLIDE_MS : 0,
          contentStartOffset: this.topInset,
          paddingLeft: this.indexDisplayOnLeft ? this.indexSidePadding() : Theme.PAGE_PADDING,
          paddingRight: this.indexDisplayOnLeft ? Theme.PAGE_PADDING : this.indexSidePadding(),
          columnsTemplate: this.columnsTemplate,
          columnsGap: GRID_GAP,
          rowsGap: this.listRowsLayout ? 0 : GRID_ROW_GAP,
          contentEndOffset: this.contentEndOffset,
          refreshing: this.refreshing,
          showRefreshIndicator: this.showRefreshIndicator,
          onRefresh: () => {
            this.onRefresh();
          },
          onScrollStart: () => {
            this.vm.covers.setCoverRestorePaused(true);
          },
          onScrollStop: () => {
            this.vm.covers.setCoverRestorePaused(false);
          },
          onScrollIndex: (first: number, last: number) => {
            this.onScrollIndex(first, last);
          }
        }) {
          this.content()
        }
      }
      .width('100%')
      .height('100%')
      .opacity(this.contentOpacity)

      if (this.indexBarVisible()) {
        AlphabetIndexHost({
          targetOnLeft: this.grip.isLeft(),
          contextKey: this.contextKey,
          letters: this.letters,
          selectedLetter: this.selectedLetter,
          topOffset: this.topInset,
          onSelect: (letter: string) => {
            this.onIndexSelect(letter);
          },
          onIndexTouch: (event: TouchEvent) => {
            this.onIndexTouch(event);
          },
          onDisplaySideChange: (onLeft: boolean) => {
            this.indexDisplayOnLeft = onLeft;
          }
        })
      }
    }
    .layoutWeight(1)
    .width('100%')
    .hitTestBehavior(this.blockTouches ? HitTestMode.Block : HitTestMode.Default)
  }
}
