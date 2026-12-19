import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { SHEET_HEADER_BOTTOM_GAP } from '../common/LayoutConstants';
import { TapButton } from './TapButton';

const SHEET_HEADER_ACTION_GAP: number = 8;
const SHEET_HEADER_TITLE_GAP: number = 2;

/** 半模态标题栏：标题、副标题、可选返回/关闭与尾部操作。 */
@ComponentV2
export struct SheetHeader {
  @Param title: ResourceStr = '';
  @Param subtitle: string = '';
  @Param showBack: boolean = false;
  @Param showClose: boolean = true;
  /** 标题过长时是否跑马灯展示（歌曲操作页等动态标题使用）。 */
  @Param titleMarquee: boolean = false;
  /** 非空时给标题挂读屏自定义动作（如长按复制歌名）。 */
  @Param titleLongPressA11y: string = '';
  @Param bottomGap: number = SHEET_HEADER_BOTTOM_GAP;
  /** 返回/关闭按钮图标颜色；播放队列等需要更醒目图标的弹层可覆盖。 */
  @Param actionColor: string = Theme.TEXT_2;
  @Event onBack: () => void = () => {
  };
  @Event onClose: () => void = () => {
  };
  @Event onTitleLongPress: () => void = () => {
  };
  @BuilderParam trailing: () => void = this.Empty;

  @Builder
  Empty() {
  }

  private titleCustomActions(): AccessibilityCustomAction[] {
    if (this.titleLongPressA11y.length === 0) {
      return [];
    }
    return [{
      name: this.titleLongPressA11y,
      onAction: () => {
        this.onTitleLongPress();
      }
    }];
  }

  build() {
    Row({ space: SHEET_HEADER_ACTION_GAP }) {
      if (this.showBack) {
        TapButton({
          iconName: 'back',
          hitSize: Theme.HIT_SIZE,
          bg: Theme.WHITE_08,
          iconSize: Theme.ICON_SIZE_SMALL,
          color: this.actionColor,
          accessibilityLabel: I18n.t('back'),
          onTap: () => {
            this.onBack();
          }
        })
      }

      Column({ space: SHEET_HEADER_TITLE_GAP }) {
        Text(this.title)
          .width('100%')
          .fontSize(Theme.F_SHEET_TITLE)
          .fontWeight(FontWeight.Bold)
          .fontColor(Theme.TEXT_1)
          .maxLines(1)
          .textOverflow({ overflow: this.titleMarquee ? TextOverflow.MARQUEE : TextOverflow.Ellipsis })
          .marqueeOptions({ start: this.titleMarquee, fadeout: true })
          .gesture(LongPressGesture({ repeat: false, duration: Theme.LONG_PRESS_MS })
            .onAction(() => {
              this.onTitleLongPress();
            }))
          .accessibilityCustomActions(this.titleLongPressA11y.length > 0
            ? this.titleCustomActions()
            : undefined)
        if (this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontSize(Theme.F_AUX)
            .fontColor(Theme.TEXT_3)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      this.trailing()

      if (this.showClose) {
        TapButton({
          iconName: 'close',
          hitSize: Theme.HIT_SIZE,
          bg: Theme.SHEET_CLOSE_BG,
          iconSize: Theme.ICON_SIZE_SMALL,
          color: Theme.ON_ACCENT,
          useMaterial: false,
          blurBackdrop: false,
          accessibilityLabel: I18n.t('close'),
          onTap: () => {
            this.onClose();
          }
        })
      }
    }
    .width('100%')
    .margin({ bottom: this.bottomGap })
  }
}
