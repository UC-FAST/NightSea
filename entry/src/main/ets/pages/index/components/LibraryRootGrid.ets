import { Theme } from '../../../common/Theme';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { GridSurface } from '../../../components/GridSurface';
import { AlphabetIndexBar } from '../../../components/library/AlphabetIndexBar';
import { GRID_GAP, GRID_ROW_GAP } from '../../../common/library/LibraryConstants';

@Component
export struct LibraryRootGrid {
  @ObjectLink vm: PlayerViewModel;
  scroller: ListScroller = new ListScroller();
  @Prop restoreIndex: number = 0;
  @Prop layoutVersion: number = 0;
  @Prop topInset: number = 0;
  @Prop paddingRight: number = Theme.PAGE_PADDING;
  @Prop columnsTemplate: string = '1fr';
  @Prop contentEndOffset: number = 0;
  @Prop letters: string[] = [];
  @Prop selectedLetter: string = '';
  @Prop manageMode: boolean = false;
  @Prop listRowsLayout: boolean = true;
  @Prop contentOpacity: number = 1;
  @Prop blockTouches: boolean = false;
  @Link refreshing: boolean;
  onRefresh: () => void = () => {
  };
  onScrollIndex: (first: number, last: number) => void = () => {
  };
  onIndexSelect: (letter: string) => void = () => {
  };
  onIndexTouch: (event: TouchEvent) => void = () => {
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
