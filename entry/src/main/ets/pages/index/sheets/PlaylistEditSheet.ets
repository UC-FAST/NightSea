import { Theme } from '../../../common/Theme';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { PlaylistPickerController } from '../../../viewmodel/controllers/PlaylistPickerController';
import { SheetPadPreset, SheetScaffold } from '../../../components/SheetScaffold';
import { PlaylistSongEditor } from '../../../components/library/PlaylistSongEditor';
import {
  HEADER_DONE_HORIZONTAL_GAP, HEADER_DONE_TRAILING_GAP, HEADER_DONE_VERTICAL_PADDING
} from '../../../common/library/LibraryConstants';
import { SHEET_SIDE_PADDING } from '../../../common/LayoutConstants';

const TITLE_TOP_GAP: number = 8;

/** 编辑歌单：全高半模态面板，复用歌曲选择器。 */
@ComponentV2
export struct PlaylistEditSheet {
  @Require @Param vm: PlayerViewModel;
  @Require @Param picker: PlaylistPickerController;
  @Param languageVersion: number = 0;
  @Param keyboardHeight: number = 0;

  @Event onClose: () => void = () => {};
  @Event onConfirm: () => void = () => {};

  @Builder
  DoneAction() {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Text($r('app.string.done'))
        .fontSize(Theme.F_SECONDARY)
        .fontWeight(FontWeight.Medium)
        .fontColor(Theme.ACCENT)
    }
    .padding({
      left: HEADER_DONE_HORIZONTAL_GAP,
      right: HEADER_DONE_TRAILING_GAP,
      top: HEADER_DONE_VERTICAL_PADDING,
      bottom: HEADER_DONE_VERTICAL_PADDING
    })
    .backgroundColor(Color.Transparent)
    .accessibilityText($r('app.string.done'))
    .accessibilityLevel('yes')
    .onClick(() => {
      this.onConfirm();
    })
  }

  @Builder
  EditContent() {
    Column() {
      PlaylistSongEditor({
        vm: this.vm,
        picker: this.picker,
        languageVersion: this.languageVersion,
        sidePadding: SHEET_SIDE_PADDING,
        onToggleSong: (songId: string) => {
          this.picker.togglePickerSong(songId);
        },
        onIndexTouch: (event: TouchEvent) => {
          this.picker.onPickerIndexTouch(event);
        }
      })
    }
    .layoutWeight(1)
    .width('100%')
  }

  build() {
    SheetScaffold({
      headerTitle: $r('app.string.edit_playlist'),
      headerBottomGap: 0,
      padPreset: SheetPadPreset.FLUSH,
      flushContentSides: true,
      topPadding: TITLE_TOP_GAP,
      fillHeight: true,
      bottomInset: this.keyboardHeight,
      onClose: () => {
        this.onClose();
      },
      trailing: (): void => {
        this.DoneAction()
      },
      content: (): void => {
        this.EditContent()
      }
    })
  }
}
