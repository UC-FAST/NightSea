import { I18n } from '../../common/I18n';
import { EMPTY_STATE_TOP_PADDING } from '../../common/LayoutConstants';
import { EmptyStateView } from '../EmptyStateView';

/** 选歌器空态：搜索无结果、云同步关闭或曲库为空时共用。 */
@ComponentV2
export struct SongPickerEmptyState {
  @Param query: string = '';
  @Param cloudOnlyHidden: boolean = false;
  @Param showNoSongs: boolean = false;

  @Event onClearSearch: () => void = () => {};

  build() {
    if (this.query.trim().length > 0) {
      EmptyStateView({
        iconName: 'search',
        title: I18n.t('no_matching_songs'),
        actionLabel: I18n.t('clear_search'),
        compact: true,
        fill: false,
        topPadding: EMPTY_STATE_TOP_PADDING,
        onAction: () => {
          this.onClearSearch();
        }
      })
    } else if (this.cloudOnlyHidden) {
      EmptyStateView({
        iconName: 'cloud-off',
        title: I18n.t('cloud_sync_turned_off'),
        compact: true,
        fill: false,
        topPadding: EMPTY_STATE_TOP_PADDING
      })
    } else if (this.showNoSongs) {
      EmptyStateView({
        iconName: 'music',
        title: I18n.t('no_songs_title'),
        compact: true,
        fill: false,
        topPadding: EMPTY_STATE_TOP_PADDING
      })
    } else {
      EmptyStateView({
        iconName: 'search',
        title: I18n.t('no_matching_songs'),
        actionLabel: I18n.t('clear_search'),
        compact: true,
        fill: false,
        topPadding: EMPTY_STATE_TOP_PADDING,
        onAction: () => {
          this.onClearSearch();
        }
      })
    }
  }
}
