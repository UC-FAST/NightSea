import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { TapButton } from './TapButton';

const DIALOG_WIDTH_PERCENT: string = '88%';
const DIALOG_MAX_WIDTH: number = 420;
const DIALOG_PADDING: number = 20;
const DIALOG_CONTENT_MAX_HEIGHT: number = 360;
const DIALOG_FIELD_GAP: number = 4;
const DIALOG_BLOCK_GAP: number = 14;
const DIALOG_HEADER_GAP: number = 16;
const DIALOG_CLOSE_SIZE: number = 34;

/** 歌曲信息页隐藏调试入口弹出的 ID / 迁移信息对话框。 */
@CustomDialog
export struct SongDebugDialog {
  controller?: CustomDialogController;
  songTitle: string = '';
  songId: string = '';
  contentHash: string = '';
  migrationInfo: string = '';

  @Builder
  Field(label: string, value: string) {
    Column({ space: DIALOG_FIELD_GAP }) {
      Text(label)
        .width('100%')
        .fontSize(Theme.F_AUX)
        .fontColor(Theme.TEXT_3)
      Text(value)
        .width('100%')
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_1)
        .copyOption(CopyOptions.LocalDevice)
        .wordBreak(WordBreak.BREAK_ALL)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column() {
      Row({ space: DIALOG_BLOCK_GAP }) {
        Column({ space: DIALOG_FIELD_GAP }) {
          Text(I18n.t('debug_info_title'))
            .width('100%')
            .fontSize(Theme.F_LIST_TITLE)
            .fontWeight(FontWeight.Bold)
            .fontColor(Theme.TEXT_1)
          if (this.songTitle.length > 0) {
            Text(this.songTitle)
              .width('100%')
              .fontSize(Theme.F_AUX)
              .fontColor(Theme.TEXT_3)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        TapButton({
          iconName: 'close',
          hitSize: DIALOG_CLOSE_SIZE,
          visualSize: DIALOG_CLOSE_SIZE,
          bg: Theme.WHITE_08,
          iconSize: 16,
          color: Theme.TEXT_2,
          useMaterial: false,
          accessibilityLabel: I18n.t('close'),
          onTap: () => {
            if (this.controller !== undefined) {
              this.controller.close();
            }
          }
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .margin({ bottom: DIALOG_HEADER_GAP })

      Scroll() {
        Column({ space: DIALOG_BLOCK_GAP }) {
          this.Field(I18n.t('debug_info_song_id'), this.songId)
          this.Field(I18n.t('debug_info_content_hash'), this.contentHash)
          this.Field(I18n.t('debug_info_migration'), this.migrationInfo)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .constraintSize({ maxHeight: DIALOG_CONTENT_MAX_HEIGHT })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width(DIALOG_WIDTH_PERCENT)
    .constraintSize({ maxWidth: DIALOG_MAX_WIDTH })
    .padding(DIALOG_PADDING)
    .backgroundColor(Theme.BG_ELEV)
    .borderRadius(Theme.R_CARD)
    .border({ width: Theme.HAIRLINE_WIDTH, color: Theme.STROKE })
  }
}
