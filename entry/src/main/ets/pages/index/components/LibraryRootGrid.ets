import { Theme } from '../../../common/Theme';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { GridSurface } from '../../../components/GridSurface';
import { AlphabetIndexBar } from '../../../components/library/AlphabetIndexBar';
import { GRID_GAP, GRID_ROW_GAP } from '../../../common/library/LibraryConstants';

@ComponentV2
export struct LibraryRootGrid {
  @Require @Param vm: PlayerViewModel;
  @Param scroller: ListScroller = new ListScroller();
  @Param restoreIndex: number = 0;
  @Param layoutVersion: number = 0;
  @Param topInset: number = 0;
  @Param paddingRight: number = Theme.PAGE_PADDING;
  @Param columnsTemplate: string = '1fr';
  @Param contentEndOffset: number = 0;
  @Param letters: string[] = [];
  @Param selectedLetter: string = '';
  @Param manageMode: boolean = false;
  @Param listRowsLayout: boolean = true;
  @Param contentOpacity: number = 1;
  @Param blockTouches: boolean = false;
  @Param refreshing: boolean = false;
  @Event onRefresh: () => void = () => {
  };
  @Event onScrollIndex: (first: number, last: number) => void = () => {
  };
  @Event onIndexSelect: (letter: string) => void = () => {
  };
  @Event onIndexTouch: (event: TouchEvent) => void = () => {
  };
  @BuilderParam content: () => void = this.EmptyContent;

  @Builder
  EmptyContent() {
  }

  private topPadding(): number {
    return this.manageMode && !this.listRowsLayout ? Theme.PAGE_PADDING : 0;
  }

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      GridSurface({
        scroller: this.scroller,
        restoreIndex: this.restoreIndex,
        layoutVersion: this.layoutVersion,
        pullToRefresh: true,
        paddingTop: this.topPadding(),
        contentStartOffset: this.topInset,
        paddingRight: this.paddingRight,
        columnsTemplate: this.columnsTemplate,
        columnsGap: GRID_GAP,
        rowsGap: this.listRowsLayout ? 0 : GRID_ROW_GAP,
        contentEndOffset: this.contentEndOffset,
        refreshing: this.refreshing,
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

      if (!this.manageMode && this.letters.length > 0) {
        AlphabetIndexBar({
          letters: this.letters,
          selectedLetter: this.selectedLetter,
          topOffset: this.topInset,
          onSelect: (letter: string) => {
            this.onIndexSelect(letter);
          },
          onIndexTouch: (event: TouchEvent) => {
            this.onIndexTouch(event);
          }
        })
      }
    }
    .layoutWeight(1)
    .width('100%')
    .opacity(this.contentOpacity)
    .hitTestBehavior(this.blockTouches ? HitTestMode.Block : HitTestMode.Default)
  }
}
