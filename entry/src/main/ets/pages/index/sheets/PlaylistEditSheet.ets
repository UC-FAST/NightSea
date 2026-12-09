import { Theme } from '../../../common/Theme';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { PlaylistPickerController } from '../../../viewmodel/controllers/PlaylistPickerController';
import { SheetHeader } from '../../../components/SheetHeader';
import { PlaylistSongEditor } from '../../../components/library/PlaylistSongEditor';
import { SHEET_SIDE_PADDING } from '../../../common/LayoutConstants';
import {
  HEADER_DONE_HORIZONTAL_GAP, HEADER_DONE_TRAILING_GAP, HEADER_DONE_VERTICAL_PADDING
} from '../../../common/library/LibraryConstants';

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
    Text($r('app.string.done'))
      .fontSize(Theme.F_SECONDARY)
      .fontWeight(FontWeight.Medium)
      .fontColor(Theme.ACCENT)
      .padding({
        left: HEADER_DONE_HORIZONTAL_GAP,
        right: HEADER_DONE_TRAILING_GAP,
        top: HEADER_DONE_VERTICAL_PADDING,
        bottom: HEADER_DONE_VERTICAL_PADDING
      })
      .accessibilityText($r('app.string.done'))
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityLevel('yes')
      .onClick(() => {
        this.onConfirm();
      })
  }

  build() {
    Column() {
      SheetHeader({
        title: $r('app.string.edit_playlist'),
        bottomGap: 0,
        onClose: () => {
          this.onClose();
        },
        trailing: (): void => {
          this.DoneAction()
        }
      })

      Column() {
        PlaylistSongEditor({
          vm: this.vm,
          picker: this.picker,
          languageVersion: this.languageVersion,
          sidePadding: 0,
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
    .width('100%')
    .height('100%')
    .padding({
      left: SHEET_SIDE_PADDING,
      right: SHEET_SIDE_PADDING,
      top: TITLE_TOP_GAP,
      bottom: this.keyboardHeight
    })
  }
}
