import { LengthMetrics } from '@kit.ArkUI';
import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { TapButton } from './TapButton';
import { PlayerMenu } from './PlayerMenu';

const DOT_SIZE: number = 6;
const DOT_GAP: number = 5;
const SELECTED_DOT_WIDTH: number = 12;
const MENU_PRESS_MS: number = 90;
const MENU_RETURN_MS: number = 150;
const MENU_PRESS_SCALE: number = 0.9;

/**
 * 播放页 / 歌词页共用顶部栏：居中双点页面指示 + 左侧收起按钮。
 * 指示点使用官方 IndicatorComponent，与 Swiper 共享控制器自动同步。
 */
@ComponentV2
export struct PlayerTopBar {
  /** true 表示当前展示歌词页（第二个点激活）。 */
  @Param lyricsActive: boolean = false;
  @Param backLabel: string = I18n.t('collapse');
  /** 横屏单页分栏没有翻页，隐藏双点指示器。 */
  @Param showDots: boolean = true;
  /** 与 Swiper 共享的外部导航点控制器，普通成员按引用传入，不能加 @Prop。 */
  @Param dotsController: IndicatorComponentController = new IndicatorComponentController();
  @Param songId: string = '';
  @Param canUpload: boolean = false;
  @Param canUploadNas: boolean = false;
  /** 在线播放仅支持部分操作，菜单按钮可见但只展示在线菜单项。 */
  @Param showMenu: boolean = true;
  @Param onlineOnly: boolean = false;

  @Event onBack: () => void = () => {
  };
  @Event onMenuAddToPlaylist: () => void = () => {
  };
  @Event onMenuShare: () => void = () => {
  };
  @Event onMenuUpload: () => void = () => {
  };
  @Event onMenuUploadNas: () => void = () => {
  };
  @Event onMenuUploadMenu: (cloudEnabled: boolean, nasEnabled: boolean) => void = () => {
  };
  @Event onMenuDownloadImport: () => void = () => {
  };
  @Event onMenuInfo: () => void = () => {
  };

  @Local private menuVisible: boolean = false;
  @Local private menuPressScale: number = 1;

  aboutToDisappear(): void {
    this.menuVisible = false;
    this.menuPressScale = 1;
  }

  @Monitor('songId')
  onSongChanged(mon?: IMonitor): void {
    this.menuVisible = false;
  }

  @Monitor('lyricsActive')
  onLyricsActiveChanged(mon?: IMonitor): void {
    this.menuVisible = false;
  }

  private menuDown(): void {
    this.getUIContext().animateTo({
      duration: MENU_PRESS_MS,
      curve: Theme.EASE
    }, () => {
      this.menuPressScale = MENU_PRESS_SCALE;
    });
  }

  private menuUp(): void {
    this.getUIContext().animateTo({
      duration: MENU_RETURN_MS,
      curve: Theme.EASE
    }, () => {
      this.menuPressScale = 1;
    });
  }

  private openMenu(): void {
    if (!this.showMenu || this.songId.length === 0) {
      return;
    }
    this.menuVisible = true;
  }

  private closeMenu(action: () => void): void {
    this.menuVisible = false;
    action();
  }

  @Builder
  PlayerMenuBuilder() {
    PlayerMenu({
      canUpload: this.canUpload,
      canUploadNas: this.canUploadNas,
      onlineOnly: this.onlineOnly,
      onAddToPlaylist: () => {
        this.closeMenu(() => {
          this.onMenuAddToPlaylist();
        });
      },
      onShare: () => {
        this.closeMenu(() => {
          this.onMenuShare();
        });
      },
      onUpload: () => {
        this.closeMenu(() => {
          this.onMenuUpload();
        });
      },
      onUploadNas: () => {
        this.closeMenu(() => {
          this.onMenuUploadNas();
        });
      },
      onUploadMenu: (cloudEnabled: boolean, nasEnabled: boolean) => {
        this.closeMenu(() => {
          this.onMenuUploadMenu(cloudEnabled, nasEnabled);
        });
      },
      onDownloadImport: () => {
        this.closeMenu(() => {
          this.onMenuDownloadImport();
        });
      },
      onInfo: () => {
        this.closeMenu(() => {
          this.onMenuInfo();
        });
      }
    })
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.showDots) {
        IndicatorComponent(this.dotsController)
          .count(2)
          .initialIndex(this.lyricsActive ? 1 : 0)
          .loop(false)
          .style(new DotIndicator()
            .itemWidth(DOT_SIZE)
            .itemHeight(DOT_SIZE)
            .selectedItemWidth(SELECTED_DOT_WIDTH)
            .selectedItemHeight(DOT_SIZE)
            .color(Theme.TEXT_3)
            .selectedColor(Theme.ACCENT)
            .space(LengthMetrics.vp(DOT_GAP)))
          .hitTestBehavior(HitTestMode.None)
      }

      Row() {
        TapButton({
          iconName: 'chevron-down',
          hitSize: Theme.HIT_SIZE,
          visualSize: Theme.CONTROL_VISUAL_SIZE,
          bg: Theme.CONTROL_BG,
          edgeColor: Theme.CONTROL_BORDER,
          iconSize: Theme.HEADER_ICON_PRIMARY,
          color: Theme.TEXT_1,
          useMaterial: true,
          accessibilityLabel: this.backLabel,
          onTap: () => {
            this.onBack();
          }
        })

        if (this.showMenu) {
          Stack() {
            TapButton({
              iconName: 'more',
            hitSize: Theme.HIT_SIZE,
            visualSize: Theme.CONTROL_VISUAL_SIZE,
            bg: Theme.CONTROL_BG,
            edgeColor: Theme.CONTROL_BORDER,
            iconSize: 22,
            color: Theme.TEXT_1,
            useMaterial: true,
            accessibilityLabel: I18n.t('more_actions'),
            onPressDown: () => {
              this.menuDown();
            },
            onPressUp: () => {
              this.menuUp();
            },
            onTap: () => {
              this.openMenu();
            }
          })
            .scale({ x: this.menuPressScale, y: this.menuPressScale })
        }
        .width(Theme.HIT_SIZE)
        .height(Theme.HIT_SIZE)
        .bindPopup(this.menuVisible, {
          builder: this.PlayerMenuBuilder,
          placement: Placement.BottomRight,
          enableArrow: false,
          autoCancel: true,
          mask: true,
          popupColor: Theme.CARD_SOLID,
          backgroundBlurStyle: BlurStyle.NONE,
          radius: Theme.R_CARD,
          shadow: ShadowStyle.OUTER_DEFAULT_MD,
          targetSpace: 8,
          focusable: true,
          onStateChange: (event: PopupStateChangeParam) => {
            this.menuVisible = event.isVisible;
          }
        })
        }
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.SpaceBetween)
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .height(Theme.TOP_BAR_HEIGHT)
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
