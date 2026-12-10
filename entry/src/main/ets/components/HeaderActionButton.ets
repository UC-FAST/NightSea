import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { DISABLED_ACTION_OPACITY } from '../common/library/LibraryConstants';
import { TapButton } from './TapButton';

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
      color: this.disabled ? Theme.TEXT_3 : Theme.TEXT_1,
      useMaterial: true,
      accessibilityLabel: this.accessibilityLabel(),
      onTap: () => {
        if (!this.disabled) {
          this.onTap();
        }
      }
    })
      .opacity(this.disabled ? DISABLED_ACTION_OPACITY : 1)
      .enabled(!this.disabled)
  }
}
