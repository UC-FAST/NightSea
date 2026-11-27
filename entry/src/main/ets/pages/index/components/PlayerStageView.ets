import { Theme } from '../../../common/Theme';
import { CoverFrame } from '../../../model/CoverFrame';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { PlayerPage } from '../../PlayerPage';
import { LyricsPage } from '../../LyricsPage';
import { PageEdgeFade } from '../../../components/PageEdgeFade';
import { PlayerDock, PLAYER_DOCK_HEIGHT } from '../../../components/PlayerDock';

@Component
export struct PlayerStageView {
  @ObjectLink vm: PlayerViewModel;
  @Prop pageIndex: number = 0;
  @Prop sideBySide: boolean = false;
  @Prop showSettings: boolean = false;
  @Prop safeTop: number = 0;
  /** 当前窗口宽高（vp）：播放页与歌词页按窗口而非整块屏幕计算。 */
  @Prop windowWidthVp: number = 0;
  @Prop windowHeightVp: number = 0;
  @Prop compactScreen: boolean = false;
  @Prop openProgress: number = -1;
  @Prop coverMorph: number = 0;
  @Prop morphActive: boolean = false;
  @Prop clickMorphTarget: number = -1;
  @Prop currentSongId: string = '';
  @Prop edgeFadeHeight: number = 0;
  swiperController: SwiperController = new SwiperController();
  pageDotsController: IndicatorComponentController = new IndicatorComponentController();
  onOpenLyrics: () => void = () => {
  };
  onCoverFrame: (frame: CoverFrame) => void = () => {
  };
  onHeaderInfoBottom: (bottom: number) => void = () => {
  };
  onOpenLyricsMenu: () => void = () => {
  };
  onPageIndexChange: (index: number) => void = () => {
  };
  onContentScroll: (selectedIndex: number, index: number, position: number,
    mainAxisLength: number) => void = () => {
  };
  onShowQueue: () => void = () => {
  };

  build() {
    if (this.sideBySide) {
      Row() {
        Stack() {
          PageEdgeFade({
            topHeight: this.edgeFadeHeight,
            bottomHeight: this.edgeFadeHeight
          })

          Column() {
            PlayerPage({
              vm: this.vm,
              safeTop: this.safeTop,
              wide: true,
              embedded: true,
              edgeFadeHeight: this.edgeFadeHeight,
              compactScreen: this.compactScreen,
              windowWidthVp: this.windowWidthVp,
              windowHeightVp: this.windowHeightVp,
              onOpenLyrics: () => {
                this.onOpenLyrics();
              },
              onCoverFrame: (frame: CoverFrame) => {
                this.onCoverFrame(frame);
              }
            })
              .width('100%')

            PlayerDock({
              vm: this.vm,
              embedded: true,
              windowHeightVp: this.windowHeightVp,
              onShowList: () => {
                this.onShowQueue();
              }
            })
              .width('100%')
              .height(PLAYER_DOCK_HEIGHT)
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
        }
        .layoutWeight(1)
        .height('100%')

        LyricsPage({
          vm: this.vm,
          safeTop: this.safeTop,
          wide: true,
          embedded: true,
          compactScreen: this.compactScreen,
          windowWidthVp: this.windowWidthVp,
          windowHeightVp: this.windowHeightVp,
          edgeFadeHeight: this.edgeFadeHeight,
          onHeaderInfoBottom: (bottom: number) => {
            this.onHeaderInfoBottom(bottom);
          },
          onOpenLyricsMenu: () => {
            this.onOpenLyricsMenu();
          },
          currentLyricIndex: this.vm.currentLyricIndex,
          songId: this.currentSongId
        })
          .width('50%')
          .height('100%')
      }
      .width('100%')
      .height('100%')
      .zIndex(1)
      .visibility(this.showSettings ? Visibility.Hidden : Visibility.Visible)
      .transition(TransitionEffect.IDENTITY)
    } else {
      Swiper(this.swiperController) {
        PlayerPage({
          vm: this.vm,
          safeTop: this.safeTop,
          wide: false,
          edgeFadeHeight: this.edgeFadeHeight,
          compactScreen: this.compactScreen,
          windowWidthVp: this.windowWidthVp,
          windowHeightVp: this.windowHeightVp,
          onOpenLyrics: () => {
            this.onOpenLyrics();
          },
          onCoverFrame: (frame: CoverFrame) => {
            this.onCoverFrame(frame);
          }
        })

        LyricsPage({
          vm: this.vm,
          safeTop: this.safeTop,
          wide: false,
          compactScreen: this.compactScreen,
          windowWidthVp: this.windowWidthVp,
          windowHeightVp: this.windowHeightVp,
          edgeFadeHeight: this.edgeFadeHeight,
          onHeaderInfoBottom: (bottom: number) => {
            this.onHeaderInfoBottom(bottom);
          },
          onOpenLyricsMenu: () => {
            this.onOpenLyricsMenu();
          },
          currentLyricIndex: this.vm.currentLyricIndex,
          songId: this.currentSongId
        })
      }
      .loop(false)
      .effectMode(EdgeEffect.None)
      .indicator(this.pageDotsController)
      .duration(Theme.D_TRANSITION)
      .curve(Theme.EASE)
      .width('100%')
      .height('100%')
      .zIndex(1)
      .visibility(this.showSettings ? Visibility.Hidden : Visibility.Visible)
      .onChange((index: number) => {
        this.onPageIndexChange(index);
      })
      .onContentDidScroll((selectedIndex: number, index: number, position: number,
        mainAxisLength: number) => {
        this.onContentScroll(selectedIndex, index, position, mainAxisLength);
      })
      .transition(TransitionEffect.IDENTITY)
    }
  }
}
