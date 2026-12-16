import { UIContext } from '@kit.ArkUI';
import { Theme } from './Theme';

const FAVORITE_POP_UP_MS: number = 110;
const FAVORITE_POP_DOWN_MS: number = 140;
const FAVORITE_POP_SCALE: number = 1.18;

/** 收藏心形弹跳动画：两次 animateTo + token 失效，避免离场后回写。 */
export class FavoritePopAnimator {
  private token: number = 0;

  play(ui: UIContext, setScale: (scale: number) => void): void {
    const token: number = ++this.token;
    ui.animateTo({
      duration: FAVORITE_POP_UP_MS,
      curve: Theme.EASE,
      onFinish: () => {
        if (token !== this.token) {
          return;
        }
        ui.animateTo({
          duration: FAVORITE_POP_DOWN_MS,
          curve: Theme.EASE
        }, () => {
          setScale(1);
        });
      }
    }, () => {
      setScale(FAVORITE_POP_SCALE);
    });
  }

  cancel(): void {
    this.token++;
  }
}
