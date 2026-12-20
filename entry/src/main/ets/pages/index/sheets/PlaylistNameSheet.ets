import { Theme } from '../../../common/Theme';
import { I18n } from '../../../common/I18n';
import { INPUT_FOCUS_DELAY_MS } from '../../../common/UiTiming';
import { SheetPadPreset, SheetScaffold } from '../../../components/SheetScaffold';
import { PlaylistPickerController } from '../../../viewmodel/controllers/PlaylistPickerController';
import {
  SHEET_BUTTON_GAP, SHEET_BUTTON_HEIGHT, SHEET_FIELD_SIDE_PADDING, SHEET_FORM_TOP_GAP,
  SHEET_INPUT_HEIGHT
} from '../../../common/LayoutConstants';

@ComponentV2
export struct PlaylistNameSheet {
  @Require @Param picker: PlaylistPickerController;
  @Param renaming: boolean = false;
  @Param subtitle: string = '';
  @Param keyboardHeight: number = 0;
  @Event onCancel: () => void = () => {};
  @Event onConfirm: () => void = () => {};

  @Builder
  PlaylistNameContent() {
    Column() {
      TextInput({ text: this.picker.playlistNameDraft, placeholder: $r('app.string.playlist_name') })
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
          this.picker.playlistNameDraft = value;
        })
        .onSubmit(() => {
          this.onConfirm();
        })

      Row({ space: SHEET_BUTTON_GAP }) {
        Button({ type: ButtonType.Capsule, stateEffect: true }) {
          Text($r('app.string.cancel'))
            .fontSize(Theme.F_SECONDARY)
            .fontColor(Theme.TEXT_2)
            .width('100%')
            .textAlign(TextAlign.Center)
        }
        .layoutWeight(1)
        .height(SHEET_BUTTON_HEIGHT)
        .padding(0)
        .backgroundColor(Theme.WHITE_05)
        .accessibilityText($r('app.string.cancel'))
        .accessibilityLevel('yes')
        .onClick(() => {
          this.onCancel();
        })
        Button({ type: ButtonType.Capsule, stateEffect: true }) {
          Text(this.renaming ? $r('app.string.save') : $r('app.string.create'))
            .fontSize(Theme.F_SECONDARY)
            .fontWeight(FontWeight.Medium)
            .fontColor(Theme.ON_ACCENT)
            .width('100%')
            .textAlign(TextAlign.Center)
        }
        .layoutWeight(1)
        .height(SHEET_BUTTON_HEIGHT)
        .padding(0)
        .backgroundColor(Theme.ACCENT)
        .accessibilityText(this.renaming ? $r('app.string.save') : $r('app.string.create'))
        .accessibilityLevel('yes')
        .onClick(() => {
          this.onConfirm();
        })
      }
      .width('100%')
      .margin({ top: SHEET_FORM_TOP_GAP })
    }
    .width('100%')
    .onAppear(() => {
      setTimeout(() => {
        focusControl.requestFocus('createPlaylistInput');
      }, INPUT_FOCUS_DELAY_MS);
    })
  }

  build() {
    SheetScaffold({
      headerTitle: this.renaming ? $r('app.string.rename_playlist') : $r('app.string.new_playlist'),
      headerSubtitle: this.subtitle,
      showClose: false,
      headerBottomGap: 0,
      padPreset: SheetPadPreset.STANDARD,
      bottomInset: this.keyboardHeight,
      content: (): void => {
        this.PlaylistNameContent()
      }
    })
  }
}
