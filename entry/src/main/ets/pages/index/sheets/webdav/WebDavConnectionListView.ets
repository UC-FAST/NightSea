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
import { webDavErrorMessage } from '../../../../service/webdav/WebDavErrorMapping';
import { showConfirmDialog } from '../../../../common/Dialog';

const ROW_HEIGHT: number = 72;
const ROW_SIDE_PADDING: number = 8;
const ACTION_BUTTON_HEIGHT: number = 42;
const FLOATING_ACTION_TOP_GAP: number = 12;

@ComponentV2
export struct WebDavConnectionListView {
  @Require @Param controller: WebDavImportController;
  @Param languageVersion: number = 0;
  /** 悬浮页头高度：列表顶部占位与空态居中避让，0 表示普通页头布局。 */
  @Param topInset: number = 0;
  /** 悬浮「添加连接」按钮距底部偏移；大于 0 时按钮叠在列表之上并在列表尾部预留滚动空间。 */
  @Param floatingActionBottomInset: number = 0;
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

  private connectionSubtitle(connection: WebDavConnection): string {
    return webDavConnectionSubtitle(connection);
  }

  private isFloatingAction(): boolean {
    return this.floatingActionBottomInset > 0;
  }

  private floatingListBottomSpacer(): number {
    if (!this.isFloatingAction()) {
      return 0;
    }
    return this.floatingActionBottomInset + ACTION_BUTTON_HEIGHT + FLOATING_ACTION_TOP_GAP;
  }

  private confirmDelete(connection: WebDavConnection): void {
    showConfirmDialog(this.getUIContext(), {
      title: $r('app.string.webdav_delete_title'),
      message: $r('app.string.webdav_delete_message'),
      confirmLabel: I18n.t('webdav_delete'),
      cancelLabel: I18n.t('webdav_cancel'),
      onConfirm: () => {
        this.controller.deleteConnection(connection).catch(() => { // silent-ok: 删除连接失败仅影响本地列表
        });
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
          .width('100%')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.MARQUEE })
          .marqueeOptions({
            start: true,
            step: 2,
            loop: -1,
            fromStart: true
          })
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
      fill: false
    })
  }

  @Builder
  ErrorBanner() {
    if (this.controller.errorKind !== undefined) {
      Column({ space: 4 }) {
        Text(webDavErrorMessage(this.controller.errorKind, this.controller.errorConnectionName))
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

  @Builder
  BottomActions() {
    Button({ type: ButtonType.Capsule, stateEffect: true }) {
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
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height(ACTION_BUTTON_HEIGHT)
    .padding(0)
    .backgroundColor(Theme.ACCENT)
    .accessibilityLevel('yes')
    .accessibilityText(I18n.t('webdav_add_connection'))
    .onClick(() => {
      this.controller.startChooseProtocol();
    })
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.Bottom }) {
        Stack({ alignContent: Alignment.Center }) {
          ListSurface({
            pullToRefresh: true,
            refreshing: this.refreshing,
            showRefreshIndicator: true,
            paddingLeft: 0,
            paddingRight: 0,
            onRefresh: () => {
              this.refresh().catch(() => { // silent-ok: 连接列表刷新只读本地配置
              });
            }
          }) {
            if (this.topInset > 0) {
              ListItem() {
                Row()
                  .width('100%')
                  .height(this.topInset)
              }
            }
            if (this.controller.errorKind !== undefined) {
              ListItem() {
                this.ErrorBanner()
              }
              .padding({ bottom: 12 })
            }
            if (this.controller.connections.length > 0) {
              ForEach(this.controller.connections, (connection: WebDavConnection) => {
                ListItem() {
                  this.ConnectionRow(connection)
                }
                .padding({ bottom: 4 })
              }, (connection: WebDavConnection) =>
                `${connection.id}-${this.languageVersion}`)
            }
            if (this.isFloatingAction()) {
              ListItem() {
                Row()
                  .width('100%')
                  .height(this.floatingListBottomSpacer())
              }
            }
          }
          if (this.controller.connections.length === 0) {
            Column() {
              this.EmptyConnections()
            }
            .width('100%')
            .padding({
              top: this.topInset,
              bottom: this.floatingListBottomSpacer()
            })
            .hitTestBehavior(HitTestMode.None)
          }
        }
        .width('100%')
        .height('100%')

        if (this.isFloatingAction()) {
          Column() {
            this.BottomActions()
          }
          .width('100%')
          .padding({ bottom: this.floatingActionBottomInset })
          .hitTestBehavior(HitTestMode.Transparent)
        }
      }
      .width('100%')
      .layoutWeight(1)

      if (!this.isFloatingAction()) {
        this.BottomActions()
      }
    }
    .width('100%')
    .layoutWeight(1)
  }
}
