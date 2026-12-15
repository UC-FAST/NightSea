import { Theme } from '../../../../common/Theme';
import { I18n } from '../../../../common/I18n';
import { Icon } from '../../../../common/Icons';
import { webDavConnectionSubtitle } from '../../../../common/WebDavPath';
import { TapButton } from '../../../../components/TapButton';
import { EmptyStateView } from '../../../../components/EmptyStateView';
import { ListSurface } from '../../../../components/ListSurface';
import { WebDavConnection } from '../../../../model/WebDavConnection';
import { syncFolderKey, WebDavSyncFolder } from '../../../../model/WebDavSyncFolder';
import { WebDavImportController } from '../../../../service/webdav/WebDavImportController';
import { WebDavFolderSyncController } from '../../../../service/webdav/WebDavFolderSyncController';
import { webDavErrorText } from './WebDavUi';

const ROW_HEIGHT: number = 72;
const ROW_SIDE_PADDING: number = 8;

@ComponentV2
export struct WebDavConnectionListView {
  @Require @Param controller: WebDavImportController;
  @Require @Param sync: WebDavFolderSyncController;
  @Param languageVersion: number = 0;
  @Param readOnly: boolean = false;
  @Local private refreshing: boolean = false;

  private async refresh(): Promise<void> {
    if (this.refreshing) {
      return;
    }
    this.refreshing = true;
    try {
      this.controller.refreshConnections();
    } finally {
      this.refreshing = false;
    }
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
        Text(webDavConnectionSubtitle(connection))
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.TEXT_3)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (!this.readOnly) {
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
          color: Theme.TEXT_2,
          useMaterial: false,
          accessibilityLabel: I18n.t('webdav_delete'),
          onTap: () => {
            this.confirmDelete(connection);
          }
        })
      }
    }
    .width('100%')
    .height(ROW_HEIGHT)
    .padding({ left: ROW_SIDE_PADDING, right: ROW_SIDE_PADDING })
    .borderRadius(Theme.R_ROW)
    .accessibilityGroup(true)
    .accessibilityText(connection.name)
    .accessibilityDescription(webDavConnectionSubtitle(connection))
    .onClick(() => {
      this.controller.connectAndBrowse(connection).catch(() => { // silent-ok: 连接失败已在面板内展示错误
      });
    })
  }

  @Builder
  EmptyConnections() {
    EmptyStateView({
      iconName: 'cloud',
      title: I18n.t('webdav_empty_connections'),
      actionLabel: this.readOnly ? '' : I18n.t('webdav_add_connection'),
      actionIcon: this.readOnly ? '' : 'plus',
      onAction: () => {
        if (!this.readOnly) {
          this.controller.startAdd();
        }
      }
    })
  }

  private keyOf(folder: WebDavSyncFolder): string {
    return syncFolderKey(folder.connectionId, folder.remotePath);
  }

  private connectionName(id: string): string {
    for (let i = 0; i < this.controller.connections.length; i++) {
      if (this.controller.connections[i].id === id) {
        return this.controller.connections[i].name;
      }
    }
    return I18n.t('webdav_sync_connection_missing');
  }

  private confirmRemoveSync(folder: WebDavSyncFolder): void {
    if (this.sync.syncing) {
      return;
    }
    const key: string = syncFolderKey(folder.connectionId, folder.remotePath);
    const name: string = folder.displayName.length > 0 ? folder.displayName : folder.remotePath;
    const count: number = this.sync.folderSongCount(folder);
    if (count === 0) {
      this.getUIContext().showAlertDialog({
        title: I18n.t('webdav_sync_remove_title'),
        message: I18n.t('remove_folder_message', name),
        autoCancel: true,
        primaryButton: {
          value: I18n.t('cancel'),
          action: () => {
          }
        },
        secondaryButton: {
          value: I18n.t('remove'),
          fontColor: Theme.DANGER,
          action: () => {
            this.sync.removeFolder(key, false).catch(() => { // silent-ok: 移除同步源失败仅影响本地配置
            });
          }
        }
      });
      return;
    }
    const buttons: AlertDialogButtonOptions[] = [
      {
        value: I18n.t('cancel'),
        action: () => {
        }
      },
      {
        value: I18n.t('remove_from_sync_only'),
        action: () => {
          this.sync.removeFolder(key, false).catch(() => { // silent-ok: 移除同步源失败仅影响本地配置
          });
        }
      },
      {
        value: I18n.t('remove_folder_and_songs', count),
        fontColor: Theme.DANGER,
        action: () => {
          this.sync.removeFolder(key, true).catch(() => { // silent-ok: 移除同步源失败仅影响本地配置
          });
        }
      }
    ];
    this.getUIContext().showAlertDialog({
      title: I18n.t('webdav_sync_remove_title'),
      message: I18n.t('remove_folder_message_with_songs', name, count),
      autoCancel: true,
      buttons: buttons
    });
  }

  @Builder
  SyncFolderRow(folder: WebDavSyncFolder) {
    Column({ space: 6 }) {
      Row({ space: 12 }) {
        Icon({ name: 'refresh', iconSize: 20, color: Theme.TEXT_2 })
        Column({ space: 3 }) {
          Text(folder.displayName.length > 0 ? folder.displayName : folder.remotePath)
            .fontSize(Theme.F_LIST_TITLE)
            .fontColor(Theme.TEXT_1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(`${this.connectionName(folder.connectionId)} · ${folder.remotePath}`)
            .fontSize(Theme.F_AUX)
            .fontColor(Theme.TEXT_3)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.sync.isFolderSyncing(this.keyOf(folder))) {
          Row({ space: 4 }) {
            LoadingProgress()
              .width(Theme.SPINNER_SIZE_MEDIUM)
              .height(Theme.SPINNER_SIZE_MEDIUM)
              .color(Theme.ACCENT)
            Text($r('app.string.webdav_sync_cancel'))
              .fontSize(Theme.F_AUX)
              .fontColor(Theme.ACCENT)
              .onClick(() => {
                this.sync.cancel();
              })
          }
        } else {
          TapButton({
            iconName: 'refresh',
            hitSize: 36,
            visualSize: 32,
            iconSize: 18,
            color: Theme.TEXT_2,
            useMaterial: false,
            accessibilityLabel: I18n.t('webdav_sync_now'),
            onTap: () => {
              this.sync.syncFolder(this.keyOf(folder), true).catch(() => { // silent-ok: 同步失败已在面板内提示
              });
            }
          })
        }
        TapButton({
          iconName: 'close',
          hitSize: 36,
          visualSize: 32,
          iconSize: 18,
          color: Theme.TEXT_3,
          useMaterial: false,
          accessibilityLabel: I18n.t('webdav_sync_remove_title'),
          onTap: () => {
            this.confirmRemoveSync(folder);
          }
        })
      }
      .width('100%')

      Row() {
        Text(this.sync.isFolderSyncing(this.keyOf(folder)) && this.sync.scanned > 0
          ? I18n.t('sync_song_progress', this.sync.processed, this.sync.scanned)
          : I18n.t('webdav_sync_song_count', this.sync.folderSongCount(folder)))
          .fontSize(Theme.F_AUX)
          .fontColor(this.sync.isFolderSyncing(this.keyOf(folder)) ? Theme.ACCENT : Theme.TEXT_3)
        Blank()
        Text($r('app.string.webdav_sync_auto'))
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.TEXT_3)
        Toggle({ type: ToggleType.Switch, isOn: folder.autoSync })
          .selectedColor(Theme.ACCENT)
          .onChange((isOn: boolean) => {
            this.sync.setAutoSync(this.keyOf(folder), isOn);
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding(12)
    .backgroundColor(Theme.WHITE_045)
    .borderRadius(Theme.R_ROW)
  }

  @Builder
  SyncSection() {
    Column({ space: 8 }) {
      Text($r('app.string.webdav_sync_folders'))
        .fontSize(Theme.F_AUX)
        .fontColor(Theme.TEXT_3)
        .width('100%')
      if (this.sync.folders.length === 0) {
        Text($r('app.string.webdav_sync_hint'))
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.TEXT_3)
          .width('100%')
      } else {
        ForEach(this.sync.folders, (folder: WebDavSyncFolder) => {
          this.SyncFolderRow(folder)
        }, (folder: WebDavSyncFolder) =>
          `${syncFolderKey(folder.connectionId, folder.remotePath)}-${folder.autoSync}`)
      }
    }
    .width('100%')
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
                }, (connection: WebDavConnection) => `${connection.id}-${this.languageVersion}`)
              }
              .width('100%')

              if (!this.readOnly) {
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
            if (!this.readOnly) {
              this.SyncSection()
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
