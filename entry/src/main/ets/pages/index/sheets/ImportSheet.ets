import { Theme } from '../../../common/Theme';
import { I18n } from '../../../common/I18n';
import { Icon } from '../../../common/Icons';
import { SheetPadPreset, SheetScaffold } from '../../../components/SheetScaffold';
import {
  CHEVRON_ICON_SIZE, DISABLED_IMPORT_OPACITY, HEADER_CONTROL_SIZE, IMPORT_LABEL_GAP, IMPORT_ROW_GAP,
  IMPORT_ROW_SIDE_PADDING
} from '../../../common/library/LibraryConstants';
import { SHEET_HEADER_BOTTOM_GAP_LARGE, SHEET_ROW_HEIGHT } from '../../../common/LayoutConstants';

@ComponentV2
export struct ImportSheet {
  @Param folderSupported: boolean = true;
  @Event onClose: () => void = () => {};
  @Event onImportFiles: () => void = () => {};
  @Event onImportFolder: () => void = () => {};
  @Event onOpenNasConnections: () => void = () => {};
  @Event onSyncFolder: () => void = () => {};

  @Builder
  ImportRow(iconName: string, title: Resource, subtitle: Resource, showSubtitle: boolean,
    dimmed: boolean, accessibilityDesc: string, onTap: () => void) {
    Row({ space: IMPORT_ROW_GAP }) {
      Row() {
        Icon({ name: iconName, iconSize: Theme.ACTION_ICON, color: Theme.TEXT_1, strokeWidth: 1.8 })
      }
      .width(HEADER_CONTROL_SIZE)
      .height(HEADER_CONTROL_SIZE)
      .borderRadius(Theme.R_FULL)
      .backgroundColor(Theme.WHITE_08)
      .justifyContent(FlexAlign.Center)

      Column({ space: IMPORT_LABEL_GAP }) {
        Text(title)
          .fontSize(Theme.F_LIST_TITLE)
          .fontColor(Theme.TEXT_1)
        if (showSubtitle) {
          Text(subtitle)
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
    .opacity(dimmed ? DISABLED_IMPORT_OPACITY : 1)
    .accessibilityText(title)
    .accessibilityDescription(accessibilityDesc)
    .accessibilityStateDescription(dimmed ? I18n.t('disabled_a11y') : '')
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityLevel('yes')
    .accessibilityGroup(true)
    .onClick(() => {
      onTap();
    })
  }

  @Builder
  ImportContent() {
    this.ImportRow('music', $r('app.string.import_files'), $r('app.string.import_folder'),
      false, false, '', () => {
        this.onImportFiles();
      })

    this.ImportRow('folder', $r('app.string.import_folder'), $r('app.string.folder_unsupported'),
      !this.folderSupported, !this.folderSupported,
      this.folderSupported ? '' : I18n.t('folder_unsupported'), () => {
        this.onImportFolder();
      })

    this.ImportRow('refresh', $r('app.string.sync_folders'), $r('app.string.folder_unsupported'),
      false, false, '', () => {
        this.onSyncFolder();
      })

    this.ImportRow('externaldrive-3', $r('app.string.import_from_webdav'),
      $r('app.string.import_from_webdav_hint'),
      false, false, '', () => {
        this.onOpenNasConnections();
      })
  }

  build() {
    SheetScaffold({
      headerTitle: $r('app.string.import_music'),
      headerBottomGap: SHEET_HEADER_BOTTOM_GAP_LARGE,
      padPreset: SheetPadPreset.STANDARD,
      onClose: () => {
        this.onClose();
      },
      content: (): void => {
        this.ImportContent()
      }
    })
  }
}
