import { Theme } from '../../../../common/Theme';
import { I18n } from '../../../../common/I18n';
import { REFRESH_INDICATOR_MIN_MS } from '../../../../common/Timing';
import { Icon } from '../../../../common/Icons';
import { webDavConnectionSubtitle } from '../../../../common/WebDavPath';
import { TapButton } from '../../../../components/TapButton';
import { EmptyStateView } from '../../../../components/EmptyStateView';
import { ListSurface } from '../../../../components/ListSurface';
import { WebDavConnection } from '../../../../model/WebDavConnection';
import { WebDavImportController } from '../../../../service/webdav/WebDavImportController';
import { WebDavPasswordState } from '../../../../service/webdav/WebDavPasswordState';
import { webDavErrorText } from './WebDavUi';

const ROW_HEIGHT: number = 72;
const ROW_SIDE_PADDING: number = 8;

@ComponentV2
export struct WebDavConnectionListView {
  @Require @Param controller: WebDavImportController;
  @Param languageVersion: number = 0;
  @Local private refreshing: boolean = false;
  private refreshTimer: number = -1;

  aboutToDisappear(): void {
    if (this.refreshTimer >= 0) {
      clearTimeout(this.refreshTimer);
      this.refreshTimer = -1;
    }
  }

  private async refresh(): Promise<void> {
    if (this.refreshing) {
      return;
    }
    this.refreshing = true;
    try {
      await this.controller.pullFromCloud();
    } finally {
      if (this.refreshTimer >= 0) {
        clearTimeout(this.refreshTimer);
        this.refreshTimer = -1;
      }
      this.refreshTimer = setTimeout(() => {
        this.refreshTimer = -1;
        this.refreshing = false;
      }, REFRESH_INDICATOR_MIN_MS);
    }
  }

  private passwordStateLabel(connection: WebDavConnection): string {
    const state: WebDavPasswordState = this.controller.passwordStatusFor(connection.id);
    if (state === WebDavPasswordState.LOCAL) {
      return I18n.t('webdav_password_state_local');
    }
    if (state === WebDavPasswordState.NOT_SYNCED) {
      return I18n.t('webdav_password_state_not_synced');
    }
    if (state === WebDavPasswordState.EMPTY) {
      return I18n.t('webdav_password_state_empty');
    }
    return '';
  }

  private connectionSubtitle(connection: WebDavConnection): string {
    const base: string = webDavConnectionSubtitle(connection);
    const label: string = this.passwordStateLabel(connection);
    return label.length > 0 ? `${base} · ${label}` : base;
  }

  private confirmDelete(connection: WebDavConnection): void {
    this.getUIContext().showAlertDialog({
      title: $r('app.string.webdav_delete_title'),
      message: $r('app.string.webdav_delete_message'),
      autoCancel: true,
      primaryButton: {
        value: I18n.t('webdav_cancel'),
        action: () => {
        }
      },
      secondaryButton: {
        value: I18n.t('webdav_delete'),
        fontColor: Theme.DANGER,
        action: () => {
          this.controller.deleteConnection(connection).catch(() => { // silent-ok: 删除连接失败仅影响本地列表
          });
        }
      }
    });
  }

  @Builder
  ConnectionRow(connection: WebDavConnection) {
    Row({ space: 12 }) {
      Icon({ name: 'externaldrive-3', iconSize: 22, color: Theme.TEXT_2 })

      Column({ space: 3 }) {
        Text(connection.name)
          .fontSize(Theme.F_LIST_TITLE)
          .fontColor(Theme.TEXT_1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.connectionSubtitle(connection))
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.TEXT_3)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      TapButton({
        iconName: 'edit',
        hitSize: 36,
        visualSize: 32,
        iconSize: 18,
        color: Theme.TEXT_2,
        useMaterial: false,
        accessibilityLabel: I18n.t('webdav_edit_connection'),
        onTap: () => {
          this.controller.startEdit(connection);
        }
      })
      TapButton({
        iconName: 'trash',
        hitSize: 36,
        visualSize: 32,
        iconSize: 18,
        color: Theme.DANGER,
        useMaterial: false,
        accessibilityLabel: I18n.t('webdav_delete'),
        onTap: () => {
          this.confirmDelete(connection);
        }
      })
    }
    .width('100%')
    .height(ROW_HEIGHT)
    .padding({ left: ROW_SIDE_PADDING, right: ROW_SIDE_PADDING })
    .borderRadius(Theme.R_ROW)
    .accessibilityGroup(true)
    .accessibilityText(connection.name)
    .accessibilityDescription(this.connectionSubtitle(connection))
    .onClick(() => {
      this.controller.startEdit(connection);
    })
  }

  @Builder
  EmptyConnections() {
    EmptyStateView({
      iconName: 'externaldrive-3',
      title: I18n.t('webdav_empty_connections'),
      actionLabel: I18n.t('webdav_add_connection'),
      actionIcon: 'plus',
      onAction: () => {
        this.controller.startAdd();
      }
    })
  }

  @Builder
  ErrorBanner() {
    if (this.controller.errorKind !== undefined) {
      Column({ space: 4 }) {
        Text(webDavErrorText(this.controller.errorKind))
          .fontSize(Theme.F_SECONDARY)
          .fontColor(Theme.DANGER)
          .width('100%')
        if (this.controller.errorDetail.length > 0) {
          Text(I18n.t('webdav_error_detail', this.controller.errorDetail))
            .fontSize(Theme.F_AUX)
            .fontColor(Theme.TEXT_3)
            .maxLines(2)
            .width('100%')
        }
      }
      .width('100%')
      .padding(12)
      .backgroundColor(Theme.WHITE_05)
      .borderRadius(Theme.R_ROW)
    }
  }

  build() {
    Column() {
      ListSurface({
        pullToRefresh: true,
        refreshing: this.refreshing,
        paddingLeft: 0,
        paddingRight: 0,
        contentEndOffset: 0,
        onRefresh: () => {
          this.refresh().catch(() => { // silent-ok: 连接列表刷新只读本地配置
          });
        }
      }) {
        ListItem() {
          Column({ space: 12 }) {
            this.ErrorBanner()
            if (this.controller.connections.length === 0) {
              this.EmptyConnections()
            } else {
              Column({ space: 4 }) {
                ForEach(this.controller.connections, (connection: WebDavConnection) => {
                  this.ConnectionRow(connection)
                }, (connection: WebDavConnection) =>
                  `${connection.id}-${this.controller.passwordStatusFor(connection.id)}-${this.languageVersion}`)
              }
              .width('100%')

              Row({ space: 8 }) {
                Icon({
                  name: 'plus',
                  iconSize: Theme.ICON_SIZE_SMALL,
                  color: Theme.ON_ACCENT,
                  strokeWidth: Theme.ICON_STROKE_BOLD
                })
                Text(I18n.t('webdav_add_connection'))
                  .fontSize(Theme.F_SECONDARY)
                  .fontColor(Theme.ON_ACCENT)
                  .fontWeight(FontWeight.Medium)
              }
              .width('100%')
              .height(42)
              .justifyContent(FlexAlign.Center)
              .borderRadius(Theme.R_FULL)
              .backgroundColor(Theme.ACCENT)
              .accessibilityRole(AccessibilityRoleType.BUTTON)
              .accessibilityLevel('yes')
              .onClick(() => {
                this.controller.startAdd();
              })
            }
          }
          .width('100%')
          .padding({ bottom: 12 })
        }
      }
    }
    .width('100%')
    .layoutWeight(1)
  }
}
