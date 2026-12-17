import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { Icon } from '../../../common/Icons';
import { webDavConnectionSubtitle } from '../../../common/WebDavPath';
import { resolveWindowHeightVp } from '../../../common/WindowMetrics';
import { DISABLED_ACTION_OPACITY } from '../../../common/library/LibraryConstants';
import { SHEET_ROW_HEIGHT } from '../../../common/LayoutConstants';
import { SheetPadPreset, SheetScaffold } from '../../../components/SheetScaffold';
import { WebDavConnection } from '../../../model/WebDavConnection';
import { isWebDavUploadConnection } from '../../../service/webdav/WebDavUploadRules';

const ROW_GAP: number = 4;
const ROW_SIDE_PADDING: number = 8;
const ROW_ACTION_GAP: number = 12;
const ICON_SIZE: number = 22;
const CHEVRON_SIZE: number = 18;
const MENU_MAX_LIST_HEIGHT: number = 420;
const MENU_MAX_WINDOW_RATIO: number = 0.6;

/** 管理栏“上传”半模态菜单：首行上传到云端，其余行显示已保存的 NAS 连接。 */
@ComponentV2
export struct UploadTargetSheet {
  @Param showCloud: boolean = false;
  @Param cloudEnabled: boolean = false;
  @Param nasConnections: WebDavConnection[] = [];
  @Param nasEnabled: boolean = false;
  @Param windowHeightVp: number = 0;
  @Event onPickCloud: () => void = () => {};
  @Event onPickNas: (connectionId: string) => void = () => {};
  @Event onToast: (message: string) => void = () => {};
  @Event onClose: () => void = () => {};

  private listHeight(): number {
    const rows: number = (this.showCloud ? 1 : 0) + this.nasConnections.length;
    if (rows <= 0) {
      return 0;
    }
    const contentHeight: number = rows * SHEET_ROW_HEIGHT + Math.max(0, rows - 1) * ROW_GAP;
    const windowHeight: number = resolveWindowHeightVp(this.windowHeightVp, this.getUIContext());
    const maxHeight: number = Math.min(MENU_MAX_LIST_HEIGHT,
      Math.max(SHEET_ROW_HEIGHT, windowHeight * MENU_MAX_WINDOW_RATIO));
    return Math.min(contentHeight, maxHeight);
  }

  private connectionKey(connection: WebDavConnection): string {
    return `${connection.id}-${connection.name}-${connection.host}-${connection.port}-${connection.rootPath}`;
  }

  private isReadOnlyConnection(connection: WebDavConnection): boolean {
    return !isWebDavUploadConnection(connection);
  }

  private isRowEnabled(connection: WebDavConnection): boolean {
    return this.nasEnabled && !this.isReadOnlyConnection(connection);
  }

  private rowTitle(connection: WebDavConnection): string {
    return I18n.t('nas_upload_to_target', connection.name);
  }

  private rowStateDescription(connection: WebDavConnection): string {
    if (this.isReadOnlyConnection(connection)) {
      return I18n.t('nas_upload_dlna_unsupported');
    }
    return this.nasEnabled ? '' : I18n.t('disabled_a11y');
  }

  @Builder
  CloudRow() {
    Row({ space: ROW_ACTION_GAP }) {
      Icon({
        name: 'cloud-arrow-up',
        iconSize: ICON_SIZE,
        color: this.cloudEnabled ? Theme.TEXT_2 : Theme.TEXT_3,
        strokeWidth: Theme.ICON_STROKE_THIN
      })
      Text($r('app.string.cloud_audio_upload_to_cloud'))
        .fontSize(Theme.F_LIST_TITLE)
        .fontColor(this.cloudEnabled ? Theme.TEXT_1 : Theme.TEXT_3)
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Icon({ name: 'chevron-right', iconSize: CHEVRON_SIZE, color: Theme.TEXT_3 })
    }
    .width('100%')
    .height(SHEET_ROW_HEIGHT)
    .padding({ left: ROW_SIDE_PADDING, right: ROW_SIDE_PADDING })
    .borderRadius(Theme.R_ROW)
    .accessibilityGroup(true)
    .accessibilityText($r('app.string.cloud_audio_upload_to_cloud'))
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityLevel('yes')
    .accessibilityStateDescription(this.cloudEnabled ? '' : I18n.t('disabled_a11y'))
    .opacity(this.cloudEnabled ? 1 : DISABLED_ACTION_OPACITY)
    .onClick(() => {
      if (!this.cloudEnabled) {
        return;
      }
      this.onPickCloud();
    })
  }

  @Builder
  NasRow(connection: WebDavConnection) {
    Row({ space: ROW_ACTION_GAP }) {
      Icon({
        name: 'externaldrive-3',
        iconSize: ICON_SIZE,
        color: this.isRowEnabled(connection) ? Theme.TEXT_2 : Theme.TEXT_3,
        strokeWidth: Theme.ICON_STROKE_THIN
      })
      Column({ space: 3 }) {
        Text(this.rowTitle(connection))
          .fontSize(Theme.F_LIST_TITLE)
          .fontColor(this.isRowEnabled(connection) ? Theme.TEXT_1 : Theme.TEXT_3)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(webDavConnectionSubtitle(connection))
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.TEXT_3)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Icon({ name: 'chevron-right', iconSize: CHEVRON_SIZE, color: Theme.TEXT_3 })
    }
    .width('100%')
    .height(SHEET_ROW_HEIGHT)
    .padding({ left: ROW_SIDE_PADDING, right: ROW_SIDE_PADDING })
    .borderRadius(Theme.R_ROW)
    .accessibilityGroup(true)
    .accessibilityText(this.rowTitle(connection))
    .accessibilityDescription(webDavConnectionSubtitle(connection))
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityLevel('yes')
    .accessibilityStateDescription(this.rowStateDescription(connection))
    .opacity(this.isRowEnabled(connection) ? 1 : DISABLED_ACTION_OPACITY)
    .onClick(() => {
      if (this.isReadOnlyConnection(connection)) {
        this.onToast(I18n.t('nas_upload_dlna_unsupported'));
        return;
      }
      if (!this.isRowEnabled(connection)) {
        return;
      }
      this.onPickNas(connection.id);
    })
  }

  @Builder
  MenuContent() {
    List({ space: ROW_GAP }) {
      if (this.showCloud) {
        ListItem() {
          this.CloudRow()
        }
      }
      ForEach(this.nasConnections, (connection: WebDavConnection) => {
        ListItem() {
          this.NasRow(connection)
        }
      }, (connection: WebDavConnection) => this.connectionKey(connection))
    }
    .width('100%')
    .height(this.listHeight())
    .scrollBar(BarState.Off)
  }

  build() {
    SheetScaffold({
      headerTitle: $r('app.string.manage_upload_short'),
      showClose: true,
      padPreset: SheetPadPreset.TIGHT,
      onClose: () => {
        this.onClose();
      },
      content: (): void => {
        this.MenuContent()
      }
    })
  }
}
