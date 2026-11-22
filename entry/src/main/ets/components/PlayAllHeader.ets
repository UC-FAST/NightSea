import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { PlayCircle } from './PlayCircle';
import { TapButton } from './TapButton';
import { sourceFilterIconName } from '../pages/index/LibraryTypes';

const PLAY_ALL_TITLE_SIZE: number = 18;
const ACTION_VISUAL_SIZE: number = 36;
const ACTION_ICON_SIZE: number = 22;
const HEADER_ACTION_GAP: number = 12;
const HEADER_VERTICAL_MARGIN: number = 12;

/** 歌曲列表和歌单详情共用的「播放全部 + 多选」标题栏。 */
@Component
export struct PlayAllHeader {
  @Prop count: number = 0;
  @Prop showSort: boolean = false;
  @Prop showSource: boolean = true;
  @Prop sourceFilter: number = 0;
  onPlayAll: () => void = () => {
  };
  onSource: () => void = () => {
  };
  onSort: () => void = () => {
  };
  onManage: () => void = () => {
  };

  build() {
    Row({ space: HEADER_ACTION_GAP }) {
      PlayCircle({
        diameter: Theme.HIT_SIZE_LARGE,
        accessibilityLabel: I18n.t('play_all'),
        onTap: () => {
          this.onPlayAll();
        }
      })

      Row() {
        Text($r('app.string.play_all_count', this.count))
          .fontSize(PLAY_ALL_TITLE_SIZE)
          .fontWeight(FontWeight.Bold)
          .fontColor(Theme.TEXT_1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }
      .height(Theme.HIT_SIZE_LARGE)
      .layoutWeight(1)
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        this.onPlayAll();
      })

      if (this.showSource) {
        TapButton({
          iconName: sourceFilterIconName(this.sourceFilter),
          hitSize: Theme.HIT_SIZE,
          visualSize: ACTION_VISUAL_SIZE,
          bg: Theme.WHITE_05,
          iconSize: ACTION_ICON_SIZE,
          color: Theme.TEXT_2,
          accessibilityLabel: I18n.t('source_filter'),
          onTap: () => {
            this.onSource();
          }
        })
      }

      if (this.showSort) {
        TapButton({
          iconName: 'sort',
          hitSize: Theme.HIT_SIZE,
          visualSize: ACTION_VISUAL_SIZE,
          bg: Theme.WHITE_05,
          iconSize: ACTION_ICON_SIZE,
          color: Theme.TEXT_2,
          accessibilityLabel: I18n.t('sort'),
          onTap: () => {
            this.onSort();
          }
        })
      }

      TapButton({
        iconName: 'checklist',
        hitSize: Theme.HIT_SIZE,
        visualSize: ACTION_VISUAL_SIZE,
        bg: Theme.WHITE_05,
        iconSize: ACTION_ICON_SIZE,
        color: Theme.TEXT_2,
        accessibilityLabel: I18n.t('manage'),
        onTap: () => {
          this.onManage();
        }
      })
    }
    .width('100%')
    .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
    .margin({ top: HEADER_VERTICAL_MARGIN, bottom: HEADER_VERTICAL_MARGIN })
  }
}
