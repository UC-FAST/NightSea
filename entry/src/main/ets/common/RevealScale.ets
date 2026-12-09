import { UIContext } from '@kit.ArkUI';
import { Theme } from './Theme';

/** 封面/收藏心的入场收束动效：先放大到 REVEAL_SCALE，再回落到 1。 */
export function playRevealScale(uiContext: UIContext, applyScale: (scale: number) => void): void {
  applyScale(Theme.REVEAL_SCALE);
  uiContext.animateTo({ duration: Theme.D_TRANSITION, curve: Theme.EASE }, () => {
    applyScale(1);
  });
}
