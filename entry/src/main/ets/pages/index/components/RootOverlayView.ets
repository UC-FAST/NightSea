import { CoverArt } from '../../../components/CoverArt';

@Component
export struct RootOverlayView {
  @Prop pageIndex: number = 0;
  @Prop showSettings: boolean = false;
  @Prop morphActive: boolean = false;
  @Prop openProgress: number = -1;
  @Prop returnProgress: number = -1;
  @Prop hasCurrent: boolean = false;
  @Prop playerCoverSize: number = 0;
  @Prop miniCoverSize: number = 0;
  @Prop coverPath: string = '';
  @Prop coverDimension: number = 0;
  @Prop coverDecodeDimension: number = 0;
  @Prop coverRadius: number = 0;
  @Prop coverScale: number = 1;
  @Prop coverX: number = 0;
  @Prop coverY: number = 0;
  @Prop coverHiddenOnCompactLyrics: boolean = false;
  /** 封面版本：云端/联网封面落盘后驱动共享封面重建。 */
  @StorageProp('coverVersion') private coverVersionMirror: number = 0;
  onCoverClick: () => void = () => {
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
          version: this.coverVersionMirror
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
