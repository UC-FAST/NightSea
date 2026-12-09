import { UIContext } from '@kit.ArkUI';
import { Theme } from '../../common/Theme';

/** 返回动画等待迷你播放器重新测量的兜底时长。 */
const RETURN_HERO_FALLBACK_MS: number = 32;
/** 先让迷你封面隐藏并渲染一帧，再切换页面。 */
const OPEN_HERO_HIDE_COVER_MS: number = 32;

export interface PageTransitionHost {
  getPageIndex: () => number;
  setPageIndex: (value: number) => void;
  setClickMorphTarget: (value: number) => void;
  setDockReveal: (value: number) => void;
  setReturnFromLyrics: (value: boolean) => void;
  setReturnProgress: (value: number) => void;
  setMorphActive: (value: boolean) => void;
  setMiniCoverHidden: (value: boolean) => void;
  setCoverMorph: (value: number) => void;
  setOpenProgress: (value: number) => void;
  playerCoverSize: () => number;
  miniCoverSize: () => number;
  isSideBySide: () => boolean;
  /** 打开/点击翻页/手动滑页收尾/返回动画是否正在进行。 */
  isCoverTransitionActive: () => boolean;
  startOpenHero: () => void;
  changeSwiperIndex: (index: number, animated: boolean) => void;
  getUIContext: () => UIContext;
}

export class PageTransitionController {
  private openHeroTimer: number = -1;
  private returnHeroTimer: number = -1;
  /** 返回动画是否在等待迷你播放器重新测量封面终点。 */
  private returnHeroPending: boolean = false;
  private openPageTimer: number = -1;
  /** 打开动画是否处于“已隐藏迷你封面、等待切页”的过渡阶段。 */
  private openPagePending: boolean = false;
  private host: PageTransitionHost = {
    getPageIndex: (): number => 0,
    setPageIndex: (value: number): void => {
    },
    setClickMorphTarget: (value: number): void => {
    },
    setDockReveal: (value: number): void => {
    },
    setReturnFromLyrics: (value: boolean): void => {
    },
    setReturnProgress: (value: number): void => {
    },
    setMorphActive: (value: boolean): void => {
    },
    setMiniCoverHidden: (value: boolean): void => {
    },
    setCoverMorph: (value: number): void => {
    },
    setOpenProgress: (value: number): void => {
    },
    playerCoverSize: (): number => 0,
    miniCoverSize: (): number => 0,
    isSideBySide: (): boolean => false,
    isCoverTransitionActive: (): boolean => false,
    startOpenHero: (): void => {
    },
    changeSwiperIndex: (index: number, animated: boolean): void => {
    },
    getUIContext: (): UIContext => {
      throw new Error('PageTransitionController is not bound');
    }
  };

  bind(host: PageTransitionHost): void {
    this.host = host;
  }

  dispose(): void {
    if (this.openHeroTimer >= 0) {
      clearTimeout(this.openHeroTimer);
      this.openHeroTimer = -1;
    }
    this.abortOpenPage();
    this.abortReturnHero();
  }

  private abortOpenPage(): void {
    this.openPagePending = false;
    if (this.openPageTimer >= 0) {
      clearTimeout(this.openPageTimer);
      this.openPageTimer = -1;
    }
  }

  /** 返回动画等待迷你播放器测量期间为 true，此时允许刷新终点坐标。 */
  isReturnHeroPending(): boolean {
    return this.returnHeroPending;
  }

  /** 迷你播放器重新布局完成后启动返回动画；重复调用幂等。 */
  startReturnHero(): void {
    if (!this.returnHeroPending) {
      return;
    }
    this.returnHeroPending = false;
    this.clearReturnHeroTimer();
    if (this.host.getPageIndex() !== 0) {
      return;
    }
    this.host.getUIContext().animateTo({
      duration: Theme.D_TRANSITION,
      curve: Theme.EASE,
      onFinish: () => {
        this.host.setReturnProgress(-1);
        this.host.setMorphActive(false);
        this.host.setMiniCoverHidden(false);
        this.host.setCoverMorph(0);
      }
    }, () => {
      this.host.setReturnProgress(1);
    });
  }

  private clearReturnHeroTimer(): void {
    if (this.returnHeroTimer >= 0) {
      clearTimeout(this.returnHeroTimer);
      this.returnHeroTimer = -1;
    }
  }

  private abortReturnHero(): void {
    this.returnHeroPending = false;
    this.clearReturnHeroTimer();
  }

  toPage(index: number): void {
    const maxPage: number = this.host.isSideBySide() ? 1 : 2;
    const target: number = index <= 0 ? 0 : (index >= maxPage ? maxPage : index);
    if (target === 0) {
      if (this.openPagePending) {
        // 打开尚未切页：取消打开并把共享封面/迷你封面复位回列表状态。
        this.abortOpenPage();
        this.host.setOpenProgress(-1);
        this.host.setMorphActive(false);
        this.host.setMiniCoverHidden(false);
        this.host.setDockReveal(0);
        return;
      }
      if (this.host.getPageIndex() === 0) {
        return;
      }
      // 打开/点击翻页/手动滑页收尾/返回动画中忽略返回，避免多个进度叠加。
      if (this.host.isCoverTransitionActive()) {
        return;
      }
      this.host.setClickMorphTarget(-1);
      this.host.setDockReveal(0);
      this.host.setReturnFromLyrics(this.host.getPageIndex() === 2);
      if (this.host.playerCoverSize() > 0 && this.host.miniCoverSize() > 0) {
        this.host.setReturnProgress(0);
        this.host.setMorphActive(true);
        this.host.setMiniCoverHidden(true);
        this.host.setPageIndex(0);
        // 迷你播放器要等列表页重新挂载后才能量到折叠后的封面坐标，
        // 先让共享封面停在播放页封面位置，量到终点后再启动返回动画。
        this.returnHeroPending = true;
        this.returnHeroTimer = setTimeout(() => {
          this.returnHeroTimer = -1;
          this.startReturnHero();
        }, RETURN_HERO_FALLBACK_MS);
      } else {
        this.host.setMiniCoverHidden(false);
        this.host.setPageIndex(0);
      }
      return;
    }
    // 32ms 内重复点击迷你播放器：忽略重复打开。
    if (this.openPagePending) {
      return;
    }
    // 等待期内重新打开播放页：取消返回动画并复位返回态，避免终点停在播放页封面。
    if (this.returnHeroPending) {
      this.abortReturnHero();
      this.host.setReturnProgress(-1);
      this.host.setCoverMorph(0);
      this.host.setMorphActive(false);
      this.host.setMiniCoverHidden(false);
    }
    // 转场进行中（含已开始的返回动画）时等它结束再允许重新展开，避免旧 onFinish 清掉新转场状态。
    if (this.host.isCoverTransitionActive()) {
      return;
    }
    const previous: number = this.host.getPageIndex();
    const fromList: boolean = previous === 0;
    if (fromList) {
      if (this.host.miniCoverSize() > 0) {
        // 阶段 1：共享封面先接管迷你封面位置，迷你封面本帧隐藏；页面仍留在列表。
        this.host.setOpenProgress(0);
        this.host.setMorphActive(true);
        this.host.setMiniCoverHidden(true);
        this.openPagePending = true;
        this.openPageTimer = setTimeout(() => {
          this.openPageTimer = -1;
          this.openPagePending = false;
          // 阶段 2：封面隐藏已渲染，切页后迷你播放器退场快照不再带封面。
          this.host.setDockReveal(1);
          this.host.setPageIndex(target);
          this.openHeroTimer = setTimeout(() => {
            this.openHeroTimer = -1;
            this.host.startOpenHero();
          }, 16);
        }, OPEN_HERO_HIDE_COVER_MS);
      } else {
        // 无迷你封面可接管：维持原有直接切页逻辑。
        this.host.setDockReveal(1);
        this.host.getUIContext().animateTo({ duration: Theme.D_TRANSITION, curve: Theme.EASE }, () => {
          this.host.setPageIndex(target);
        });
      }
    } else {
      this.host.setPageIndex(target);
      this.host.setDockReveal(1);
      if (previous !== target) {
        if (previous === 1 && target === 2 && this.host.playerCoverSize() > 0) {
          this.host.setCoverMorph(0);
          this.host.setMorphActive(true);
          this.host.setClickMorphTarget(2);
          this.host.getUIContext().animateTo({
            duration: Theme.D_TRANSITION,
            curve: Theme.EASE,
            onFinish: () => {
              if (this.host.getPageIndex() === 2) {
                this.host.setMorphActive(false);
                this.host.setCoverMorph(1);
              }
              this.host.setClickMorphTarget(-1);
            }
          }, () => {
            this.host.setCoverMorph(1);
          });
        } else if (previous === 2 && target === 1 && this.host.playerCoverSize() > 0) {
          this.host.setCoverMorph(1);
          this.host.setMorphActive(true);
          this.host.setClickMorphTarget(1);
          this.host.getUIContext().animateTo({
            duration: Theme.D_TRANSITION,
            curve: Theme.EASE,
            onFinish: () => {
              if (this.host.getPageIndex() === 1) {
                this.host.setMorphActive(false);
                this.host.setCoverMorph(0);
              }
              this.host.setClickMorphTarget(-1);
            }
          }, () => {
            this.host.setCoverMorph(0);
          });
        }
        this.host.changeSwiperIndex(target - 1, true);
      }
    }
  }
}
