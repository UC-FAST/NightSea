import { CoverArt } from '../../../components/CoverArt';

@ComponentV2
export struct RootOverlayView {
  @Param pageIndex: number = 0;
  @Param showSettings: boolean = false;
  @Param morphActive: boolean = false;
  @Param openProgress: number = -1;
  @Param returnProgress: number = -1;
  @Param hasCurrent: boolean = false;
  @Param playerCoverSize: number = 0;
  @Param miniCoverSize: number = 0;
  @Param coverPath: string = '';
  @Param coverDimension: number = 0;
  @Param coverDecodeDimension: number = 0;
  @Param coverRadius: number = 0;
  @Param coverScale: number = 1;
  @Param coverX: number = 0;
  @Param coverY: number = 0;
  @Param coverHiddenOnCompactLyrics: boolean = false;
  /** 封面版本：云端/联网封面落盘后驱动共享封面重建。 */
  @Param coverVersion: number = 0;
  @Event onCoverClick: () => void = () => {
  };

  build() {
    Stack() {
      if (this.hasCurrent &&
        (this.playerCoverSize > 0 || (this.openProgress >= 0 && this.miniCoverSize > 0)) &&
        (this.pageIndex > 0 || this.returnProgress >= 0 || this.openProgress >= 0)) {
        CoverArt({
          path: this.coverPath,
          dimension: this.coverDimension,
          decodeDimension: this.coverDecodeDimension,
          radius: this.coverRadius,
          contentScale: this.coverScale,
          version: this.coverVersion
        })
          .position({ x: this.coverX, y: this.coverY })
          .visibility(!this.showSettings && !this.coverHiddenOnCompactLyrics &&
            (this.pageIndex >= 1 || this.morphActive || this.openProgress >= 0 ||
            this.returnProgress >= 0) ? Visibility.Visible : Visibility.Hidden)
          .transition(TransitionEffect.IDENTITY)
          .hitTestBehavior(HitTestMode.Transparent)
          .onClick(() => {
            this.onCoverClick();
          })
          .zIndex(2)
      }
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
    .zIndex(2)
  }
}
