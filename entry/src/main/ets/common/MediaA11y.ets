import { I18n } from './I18n';
import { cloudSyncBadgeLabelKey } from '../model/CloudSyncBadgeState';

/** 用统一分隔符拼接非空读屏片段。 */
export function joinA11yParts(parts: string[]): string {
  const kept: string[] = [];
  for (let i = 0; i < parts.length; i++) {
    if (parts[i].length > 0) {
      kept.push(parts[i]);
    }
  }
  return kept.join(I18n.t('clause_separator'));
}

/** 多选状态朗读文本；非多选返回空串。 */
export function selectionStateText(selectable: boolean, selected: boolean): string {
  if (!selectable) {
    return '';
  }
  return selected ? I18n.t('selected_a11y') : I18n.t('not_selected_a11y');
}

/** 云端角标朗读文本；无角标返回空串。 */
export function cloudStateA11yText(cloudState: number): string {
  const key: string = cloudSyncBadgeLabelKey(cloudState);
  return key.length > 0 ? I18n.t(key) : '';
}

/** 长按自定义读屏动作；label 为空时不暴露动作。 */
export function longPressCustomActions(label: string, onAction: () => void): AccessibilityCustomAction[] {
  if (label.length === 0) {
    return [];
  }
  return [{
    name: label,
    onAction: () => {
      onAction();
    }
  }];
}

/** 集合卡片/行的朗读文本。 */
export function collectionA11yLabel(title: string, secondary: string, cloudState: number): string {
  return joinA11yParts([title, secondary, cloudStateA11yText(cloudState)]);
}

/** 歌曲卡片/行的朗读文本。 */
export function songA11yLabel(title: string, subtitle: string, cloudState: number,
  remoteOnly: boolean = false): string {
  return joinA11yParts([
    I18n.displaySongTitle(title),
    subtitle,
    remoteOnly ? I18n.t('nas_playback_a11y') : '',
    cloudStateA11yText(cloudState)
  ]);
}

/** 收藏按钮朗读文本。 */
export function favoriteActionA11yLabel(isFavorite: boolean): string {
  return isFavorite ? I18n.t('unfavorite_a11y') : I18n.t('favorite');
}
