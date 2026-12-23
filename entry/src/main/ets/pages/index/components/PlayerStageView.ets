import { common } from '@kit.AbilityKit';
import { Theme } from '../../../common/Theme';
import { CoverFrame } from '../../../model/CoverFrame';
import { Song } from '../../../model/Song';
import { KnockShareService } from '../../../service/KnockShareService';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { PlayerPage } from '../../PlayerPage';
import { LyricsPage } from '../../LyricsPage';
import { PageEdgeFade } from '../../../components/PageEdgeFade';
import { PlayerDock, PLAYER_DOCK_EMBEDDED_HEIGHT } from '../../../components/PlayerDock';
import { PLAYER_EMBEDDED_BOTTOM_GAP } from '../../../common/DisplaySize';
import { SIDE_BY_SIDE_STAGE_SPLIT } from '../../../common/LayoutConstants';

@ComponentV2
export struct PlayerStageView {
  @Require @Param vm: PlayerViewModel;
  @Param sideBySide: boolean = false;
  /** 非分栏时歌词页是否已切入/露出（含滑动露出与已切到歌词页）；进入后直接居中当前行。 */
  @Param lyricsActive: boolean = false;
  @Param safeTop: number = 0;
  /** 当前窗口宽高（vp）：播放页与歌词页按窗口而非整块屏幕计算。 */
  @Param windowWidthVp: number = 0;
  @Param windowHeightVp: number = 0;
  /** 根 Stack 在窗口中的原点，用于把播放页封面换算成根层坐标。 */
  @Param rootOriginX: number = 0;
  @Param rootOriginY: number = 0;
  @Param compactScreen: boolean = false;
  /** 播放页稳定态：允许封面长按拖给小艺（下半区占位沿用）。 */
  @Param coverDragEnabled: boolean = false;
  @Param currentSongId: string = '';
  @Param edgeFadeHeight: number = 0;
  @Param swiperController: SwiperController = new SwiperController();
  @Param pageDotsController: IndicatorComponentController = new IndicatorComponentController();
  @Param shareActive: boolean = true;
  @Event onOpenLyrics: () => void = () => {
  };
  @Event onOpenSongMeta: () => void = () => {
  };
  @Event onCoverFrame: (frame: CoverFrame) => void = () => {
  };
  @Event onHeaderInfoBottom: (bottom: number) => void = () => {
  };
  @Event onOpenLyricsMenu: () => void = () => {
  };
  @Event onPageIndexChange: (index: number) => void = () => {
  };
  @Event onContentScroll: (selectedIndex: number, index: number, position: number, mainAxisLength: number) => void = () => {
  };
  @Event onShowQueue: () => void = () => {
  };
  /** 播放页下滑关闭：由 Index 收起整个播放舞台。 */
  @Event onCollapsePlayer: () => void = () => {
  };
  private knockShare: KnockShareService = new KnockShareService();

  aboutToAppear(): void {
    this.syncKnockShare();
  }

  aboutToDisappear(): void {
    this.knockShare.stop();
  }

  @Monitor('shareActive')
  onShareActiveChanged(mon?: IMonitor): void {
    this.syncKnockShare();
  }

  private syncKnockShare(): void {
    if (!this.shareActive) {
      this.knockShare.stop();
      return;
    }
    const host: common.Context | undefined = this.getUIContext().getHostContext();
    if (host === undefined) {
      return;
    }
    const context: common.UIAbilityContext = host as common.UIAbilityContext;
    this.knockShare.start(context, (): Song | undefined => this.vm.currentSong());
  }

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
              rootOriginX: this.rootOriginX,
              rootOriginY: this.rootOriginY,
              onOpenLyrics: () => {
                this.onOpenLyrics();
              },
              onOpenSongMeta: () => {
                this.onOpenSongMeta();
              },
              onCoverFrame: (frame: CoverFrame) => {
                this.onCoverFrame(frame);
              },
              onSwipeDown: () => {
                this.onCollapsePlayer();
              }
            })
              .width('100%')

            PlayerDock({
              vm: this.vm,
              embedded: true,
              windowHeightVp: this.windowHeightVp,
              onShowList: () => {
                this.onShowQueue();
              },
              onOpenLyricsMenu: () => {
                this.onOpenLyricsMenu();
              }
            })
              .width('100%')
              .height(PLAYER_DOCK_EMBEDDED_HEIGHT)
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .padding({
            top: this.safeTop + Theme.TOP_BAR_HEIGHT,
            bottom: PLAYER_EMBEDDED_BOTTOM_GAP
          })
        }
        .layoutWeight(1)
        .height('100%')

        LyricsPage({
          vm: this.vm,
          safeTop: this.safeTop,
          active: true,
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
          onOpenSongMeta: () => {
            this.onOpenSongMeta();
          },
          songId: this.currentSongId
        })
          .width(SIDE_BY_SIDE_STAGE_SPLIT)
          .height('100%')
      }
      .width('100%')
      .height('100%')
      .zIndex(1)
      .transition(TransitionEffect.IDENTITY)
    } else {
      Swiper(this.swiperController) {
        PlayerPage({
          vm: this.vm,
          safeTop: this.safeTop,
          wide: false,
          edgeFadeHeight: this.edgeFadeHeight,
          compactScreen: this.compactScreen,
          coverDragEnabled: this.coverDragEnabled,
          windowWidthVp: this.windowWidthVp,
          windowHeightVp: this.windowHeightVp,
          rootOriginX: this.rootOriginX,
          rootOriginY: this.rootOriginY,
          onOpenLyrics: () => {
            this.onOpenLyrics();
          },
          onOpenSongMeta: () => {
            this.onOpenSongMeta();
          },
          onCoverFrame: (frame: CoverFrame) => {
            this.onCoverFrame(frame);
          },
          onSwipeDown: () => {
            this.onCollapsePlayer();
          }
        })

        LyricsPage({
          vm: this.vm,
          safeTop: this.safeTop,
          active: this.lyricsActive,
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
          onOpenSongMeta: () => {
            this.onOpenSongMeta();
          },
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
