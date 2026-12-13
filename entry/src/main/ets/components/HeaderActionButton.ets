import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { TapButton } from './TapButton';

const HEADER_PRESS_MS: number = 90;
const HEADER_RETURN_MS: number = 150;
const HEADER_PRESS_SCALE: number = 0.9;

/**
 * 顶部圆形操作按钮。
 *
 * 热区、背景、颜色和图标尺寸统一在此收敛，调用点只传图标与点击行为，
 * 避免同款按钮在不同页面各自传 22/24 导致视觉不一致。
 */
@ComponentV2
export struct HeaderActionButton {
  @Param iconName: string = '';
  @Param disabled: boolean = false;
  @Event onTap: () => void = () => {
  };

  @Local private pressScale: number = 1;

  private pressDown(): void {
    if (this.disabled) {
      return;
    }
    this.getUIContext().animateTo({
      duration: HEADER_PRESS_MS,
      curve: Theme.EASE
    }, () => {
      this.pressScale = HEADER_PRESS_SCALE;
    });
  }

  private pressUp(): void {
    if (this.disabled) {
      return;
    }
    this.getUIContext().animateTo({
      duration: HEADER_RETURN_MS,
      curve: Theme.EASE
    }, () => {
      this.pressScale = 1;
    });
  }

  /** 图标路径在 24 网格中的占比不同，按语义分配两档尺寸做视觉平衡。 */
  private iconSize(): number {
    if (this.iconName === 'plus' || this.iconName === 'settings') {
      return Theme.HEADER_ICON_PRIMARY;
    }
    return Theme.HEADER_ICON_SECONDARY;
  }

  private accessibilityLabel(): string {
    if (this.iconName === 'back' || this.iconName === 'chevron-backward') {
      return I18n.t('back');
    }
    if (this.iconName === 'plus') {
      return I18n.t('add');
    }
    if (this.iconName === 'edit') {
      return I18n.t('rename');
    }
    if (this.iconName === 'settings') {
      return I18n.t('settings');
    }
    if (this.iconName === 'search') {
      return I18n.t('search_a11y');
    }
    if (this.iconName === 'grid') {
      return I18n.t('view_grid');
    }
    if (this.iconName === 'list') {
      return I18n.t('view_list');
    }
    return I18n.t('action_a11y');
  }

  build() {
    TapButton({
      iconName: this.iconName,
      hitSize: Theme.HEADER_HIT,
      bg: Theme.CONTROL_BG,
      edgeColor: Theme.CONTROL_BORDER,
      iconSize: this.iconSize(),
      color: Theme.TEXT_1,
      dimColor: Theme.TEXT_3,
      disabled: this.disabled,
      useMaterial: true,
      accessibilityLabel: this.accessibilityLabel(),
      onPressDown: () => {
        this.pressDown();
      },
      onPressUp: () => {
        this.pressUp();
      },
      onTap: () => {
        this.onTap();
      }
    })
      .scale({ x: this.pressScale, y: this.pressScale })
  }
}
