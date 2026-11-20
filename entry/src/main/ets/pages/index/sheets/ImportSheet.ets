import { Theme } from '../../../common/Theme';
import { Icon } from '../../../common/Icons';
import { SheetHeader } from '../../../components/SheetHeader';
import {
  CHEVRON_ICON_SIZE, DISABLED_IMPORT_OPACITY, HEADER_CONTROL_SIZE, IMPORT_LABEL_GAP, IMPORT_ROW_GAP,
  IMPORT_ROW_SIDE_PADDING, SHEET_BOTTOM_PADDING, SHEET_HEADER_BOTTOM_GAP_LARGE, SHEET_ROW_HEIGHT,
  SHEET_SIDE_PADDING, SHEET_TOP_PADDING
} from '../LibraryConstants';

@Component
export struct ImportSheet {
  @Prop folderSupported: boolean = true;
  onClose: () => void = () => {};
  onImportFiles: () => void = () => {};
  onImportFolder: () => void = () => {};
  onSyncFolder: () => void = () => {};

  build() {
    Column() {
      SheetHeader({
        title: $r('app.string.import_music'),
        bottomGap: SHEET_HEADER_BOTTOM_GAP_LARGE,
        onClose: () => {
          this.onClose();
        }
      })

      Row({ space: IMPORT_ROW_GAP }) {
        Row() {
          Icon({ name: 'music', iconSize: Theme.ACTION_ICON, color: Theme.TEXT_1, strokeWidth: 1.8 })
        }
        .width(HEADER_CONTROL_SIZE)
        .height(HEADER_CONTROL_SIZE)
        .borderRadius(Theme.R_FULL)
        .backgroundColor(Theme.WHITE_08)
        .justifyContent(FlexAlign.Center)

        Column({ space: IMPORT_LABEL_GAP }) {
          Text($r('app.string.import_files'))
            .fontSize(Theme.F_LIST_TITLE)
            .fontColor(Theme.TEXT_1)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Icon({ name: 'chevron-right', iconSize: CHEVRON_ICON_SIZE, color: Theme.TEXT_3 })
      }
      .width('100%')
      .height(SHEET_ROW_HEIGHT)
      .padding({ left: IMPORT_ROW_SIDE_PADDING, right: IMPORT_ROW_SIDE_PADDING })
      .borderRadius(Theme.R_ROW)
      .onClick(() => {
        this.onImportFiles();
      })

      Row({ space: IMPORT_ROW_GAP }) {
        Row() {
          Icon({ name: 'folder', iconSize: Theme.ACTION_ICON, color: Theme.TEXT_1, strokeWidth: 1.8 })
        }
        .width(HEADER_CONTROL_SIZE)
        .height(HEADER_CONTROL_SIZE)
        .borderRadius(Theme.R_FULL)
        .backgroundColor(Theme.WHITE_08)
        .justifyContent(FlexAlign.Center)

        Column({ space: IMPORT_LABEL_GAP }) {
          Text($r('app.string.import_folder'))
            .fontSize(Theme.F_LIST_TITLE)
            .fontColor(Theme.TEXT_1)
          if (!this.folderSupported) {
            Text($r('app.string.folder_unsupported'))
              .fontSize(Theme.F_AUX)
              .fontColor(Theme.TEXT_3)
              .maxLines(2)
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Icon({ name: 'chevron-right', iconSize: CHEVRON_ICON_SIZE, color: Theme.TEXT_3 })
      }
      .width('100%')
      .height(SHEET_ROW_HEIGHT)
      .padding({ left: IMPORT_ROW_SIDE_PADDING, right: IMPORT_ROW_SIDE_PADDING })
      .borderRadius(Theme.R_ROW)
      .opacity(this.folderSupported ? 1 : DISABLED_IMPORT_OPACITY)
      .onClick(() => {
        this.onImportFolder();
      })

      Row({ space: IMPORT_ROW_GAP }) {
        Row() {
          Icon({ name: 'refresh', iconSize: Theme.ACTION_ICON, color: Theme.TEXT_1, strokeWidth: 1.8 })
        }
        .width(HEADER_CONTROL_SIZE)
        .height(HEADER_CONTROL_SIZE)
        .borderRadius(Theme.R_FULL)
        .backgroundColor(Theme.WHITE_08)
        .justifyContent(FlexAlign.Center)

        Column({ space: IMPORT_LABEL_GAP }) {
          Text($r('app.string.sync_folders'))
            .fontSize(Theme.F_LIST_TITLE)
            .fontColor(Theme.TEXT_1)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Icon({ name: 'chevron-right', iconSize: CHEVRON_ICON_SIZE, color: Theme.TEXT_3 })
      }
      .width('100%')
      .height(SHEET_ROW_HEIGHT)
      .padding({ left: IMPORT_ROW_SIDE_PADDING, right: IMPORT_ROW_SIDE_PADDING })
      .borderRadius(Theme.R_ROW)
      .onClick(() => {
        this.onSyncFolder();
      })
    }
    .width('100%')
    .padding({
      left: SHEET_SIDE_PADDING,
      right: SHEET_SIDE_PADDING,
      top: SHEET_TOP_PADDING,
      bottom: SHEET_BOTTOM_PADDING
    })
  }
}
