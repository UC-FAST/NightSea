import { Theme } from '../../../common/Theme';
import { I18n } from '../../../common/I18n';
import { INPUT_FOCUS_DELAY_MS } from '../../../common/Timing';
import { SheetHeader } from '../../../components/SheetHeader';
import { PlaylistPickerController } from '../../../viewmodel/controllers/PlaylistPickerController';
import {
  SHEET_BOTTOM_PADDING, SHEET_BUTTON_GAP, SHEET_BUTTON_HEIGHT, SHEET_FIELD_SIDE_PADDING, SHEET_FORM_TOP_GAP,
  SHEET_INPUT_HEIGHT, SHEET_SIDE_PADDING, SHEET_TOP_PADDING
} from '../../../common/LayoutConstants';

@ComponentV2
export struct CreatePlaylistSheet {
  @Require @Param picker: PlaylistPickerController;
  @Param renaming: boolean = false;
  @Param subtitle: string = '';
  @Param keyboardHeight: number = 0;
  @Event onCancel: () => void = () => {};
  @Event onConfirm: () => void = () => {};

  build() {
    Column() {
      SheetHeader({
        title: this.renaming ? $r('app.string.rename_playlist') : $r('app.string.new_playlist'),
        subtitle: this.subtitle,
        showClose: false,
        bottomGap: 0
      })

      TextInput({ text: this.picker.createName, placeholder: $r('app.string.playlist_name') })
        .height(SHEET_INPUT_HEIGHT)
        .margin({ top: SHEET_FORM_TOP_GAP })
        .padding({ left: SHEET_FIELD_SIDE_PADDING, right: SHEET_FIELD_SIDE_PADDING })
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_1)
        .placeholderColor(Theme.TEXT_3)
        .backgroundColor(Theme.WHITE_06)
        .borderRadius(Theme.R_FULL)
        .border({ width: Theme.HAIRLINE_WIDTH, color: Theme.STROKE })
        .caretColor(Theme.ACCENT)
        .id('createPlaylistInput')
        .defaultFocus(true)
        .accessibilityText(I18n.t('playlist_name'))
        .enterKeyType(EnterKeyType.Done)
        .onChange((value: string) => {
          this.picker.createName = value;
        })
        .onSubmit(() => {
          this.onConfirm();
        })

      Row({ space: SHEET_BUTTON_GAP }) {
        Text($r('app.string.cancel'))
          .fontSize(Theme.F_SECONDARY)
          .fontColor(Theme.TEXT_2)
          .layoutWeight(1)
          .height(SHEET_BUTTON_HEIGHT)
          .textAlign(TextAlign.Center)
          .borderRadius(Theme.R_FULL)
          .backgroundColor(Theme.WHITE_05)
          .accessibilityText($r('app.string.cancel'))
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityLevel('yes')
          .onClick(() => {
            this.onCancel();
          })
        Text(this.renaming ? $r('app.string.save') : $r('app.string.create'))
          .fontSize(Theme.F_SECONDARY)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.ON_ACCENT)
          .layoutWeight(1)
          .height(SHEET_BUTTON_HEIGHT)
          .textAlign(TextAlign.Center)
          .borderRadius(Theme.R_FULL)
          .backgroundColor(Theme.ACCENT)
          .accessibilityText(this.renaming ? $r('app.string.save') : $r('app.string.create'))
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityLevel('yes')
          .onClick(() => {
            this.onConfirm();
          })
      }
      .width('100%')
      .margin({ top: SHEET_FORM_TOP_GAP })
    }
    .width('100%')
    .padding({
      left: SHEET_SIDE_PADDING,
      right: SHEET_SIDE_PADDING,
      top: SHEET_TOP_PADDING,
      bottom: SHEET_BOTTOM_PADDING + this.keyboardHeight
    })
    .onAppear(() => {
      setTimeout(() => {
        focusControl.requestFocus('createPlaylistInput');
      }, INPUT_FOCUS_DELAY_MS);
    })
  }
}
