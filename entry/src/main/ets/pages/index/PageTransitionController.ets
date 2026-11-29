import { UIContext } from '@kit.ArkUI';
import { Theme } from '../../common/Theme';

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
  startOpenHero: () => void;
  changeSwiperIndex: (index: number, animated: boolean) => void;
  getUIContext: () => UIContext;
}

export class PageTransitionController {
  private openHeroTimer: number = -1;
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
  }

  toPage(index: number): void {
    const maxPage: number = this.host.isSideBySide() ? 1 : 2;
    const target: number = index <= 0 ? 0 : (index >= maxPage ? maxPage : index);
    if (target === 0) {
      if (this.host.getPageIndex() === 0) {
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
      } else {
        this.host.setMiniCoverHidden(false);
        this.host.setPageIndex(0);
      }
      return;
    }
    const previous: number = this.host.getPageIndex();
    const fromList: boolean = previous === 0;
    if (fromList) {
      this.host.setDockReveal(1);
      if (this.host.miniCoverSize() > 0) {
        this.host.setOpenProgress(0);
        this.host.setMorphActive(true);
        // 迷你封面立即隐藏，由共享 hero 封面从同一位置接管，避免两层封面重叠渐隐。
        this.host.setMiniCoverHidden(true);
        this.host.setPageIndex(target);
        this.openHeroTimer = setTimeout(() => {
          this.openHeroTimer = -1;
          this.host.startOpenHero();
        }, 16);
      } else {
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
