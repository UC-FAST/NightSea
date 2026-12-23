import { I18n } from '../../common/I18n';
import { Theme } from '../../common/Theme';
import { VisualLevel } from '../../common/VisualLevel';
import { Icon } from '../../common/Icons';
import {
  DISABLED_ACTION_OPACITY, LIST_BOTTOM_PADDING, MANAGE_ACTION_GAP,
  MANAGE_ACTION_PADDING, MANAGE_DOWNLOAD_PILL_MIN_WIDTH, MANAGE_DOWNLOAD_PILL_SIDE_PADDING,
  MANAGE_PLAYLIST_PILL_WIDTH, MINI_PLAYER_LIFT, MINI_PLAYER_MAX_WIDTH, PLAYER_GLASS_BRIGHTNESS,
  PLAYER_GLASS_SATURATION
} from '../../common/library/LibraryConstants';
import {
  ManageUploadAction,
  isManageCloudUploadEnabled,
  isManageNasUploadEnabled,
  resolveManageUploadAction
} from '../../common/library/ManageUploadRules';
import {
  UploadTargetKind,
  resolveUploadTargetKind,
  uploadTargetIconName
} from '../../common/library/UploadTargetRules';

const UPLOAD_MENU_ICON_SIZE: number = 24;

@ComponentV2
export struct ManageBar {
  @Param selectedCount: number = 0;
  @Param managePlaylists: boolean = false;
  @Param removeFromPlaylist: boolean = false;
  /** 已登录且云同步开启时才显示批量上传。 */
  @Param cloudUploadAvailable: boolean = false;
  /** 选中项中仅本地可上传的数量；为 0 时上传按钮置灰。 */
  @Param cloudUploadableCount: number = 0;
  /** 当前保存的 NAS 连接数量；大于 0 时显示上传入口。 */
  @Param nasConnectionCount: number = 0;
  /** 选中项中可上传到 NAS 的本地歌曲数量；为 0 时置灰。 */
  @Param nasUploadableCount: number = 0;
  /** 远端目录管理态：只显示下载导入，不显示本地歌曲操作。 */
  @Param downloadMode: boolean = false;
  /** NAS 根连接管理态：只显示删除连接。 */
  @Param connectionMode: boolean = false;
  @Param downloadEnabled: boolean = true;
  @Event onDownload: () => void = () => {};
  @Event onFavorite: () => void = () => {};
  @Event onAddToPlaylist: () => void = () => {};
  @Event onOpenUploadTargets: (cloudEnabled: boolean, nasEnabled: boolean) => void = () => {};
  @Event onUploadCloud: () => void = () => {};
  @Event onUploadNas: () => void = () => {};
  @Event onRemoveFromPlaylist: () => void = () => {};
  @Event onBlock: () => void = () => {};
  @Event onDelete: () => void = () => {};

  private uploadAction(): ManageUploadAction {
    return resolveManageUploadAction(this.cloudUploadAvailable, this.cloudUploadableCount,
      this.nasConnectionCount, this.nasUploadableCount);
  }

  private uploadEnabled(): boolean {
    return this.uploadAction() !== ManageUploadAction.NONE;
  }

  private cloudUploadEnabled(): boolean {
    return isManageCloudUploadEnabled(this.cloudUploadAvailable, this.cloudUploadableCount);
  }

  private nasUploadEnabled(): boolean {
    return isManageNasUploadEnabled(this.nasConnectionCount, this.nasUploadableCount);
  }

  private uploadIconName(): string {
    const kind: UploadTargetKind = resolveUploadTargetKind(this.cloudUploadEnabled(),
      this.nasUploadEnabled());
    return uploadTargetIconName(kind);
  }

  private handleUploadTap(): void {
    const action: ManageUploadAction = this.uploadAction();
    if (action === ManageUploadAction.NONE) {
      return;
    }
    if (action === ManageUploadAction.DIRECT_CLOUD) {
      this.onUploadCloud();
      return;
    }
    if (action === ManageUploadAction.DIRECT_NAS) {
      this.onUploadNas();
      return;
    }
    this.onOpenUploadTargets(this.cloudUploadEnabled(), this.nasUploadEnabled());
  }

  @Builder
  DeleteAction() {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Column({ space: MANAGE_ACTION_GAP }) {
        Icon({
          name: this.managePlaylists ? 'remove-songlist' : 'trash',
          iconSize: 24,
          color: Theme.DANGER,
          strokeWidth: Theme.ICON_STROKE_THIN
        })
        Text($r('app.string.delete'))
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.DANGER)
          .maxLines(1)
      }
      .justifyContent(FlexAlign.Center)
    }
    .layoutWeight(1)
    .height(Theme.ACTION_ROW)
    .padding(0)
    .backgroundColor(Color.Transparent)
    .borderRadius(Theme.R_THUMB)
    .enabled(this.selectedCount > 0)
    .accessibilityStateDescription(this.selectedCount > 0 ? '' : I18n.t('disabled_a11y'))
    .opacity(this.selectedCount > 0 ? 1 : DISABLED_ACTION_OPACITY)
    .animation({ duration: Theme.D_DISABLED, curve: Theme.EASE })
    .onClick(() => {
      if (this.selectedCount > 0) {
        this.onDelete();
      }
    })
  }

  build() {
    Column() {
      Column() {
        if (this.connectionMode) {
          Row() {
            this.DeleteAction()
          }
          .width('100%')
        } else if (this.downloadMode) {
          Button({ type: ButtonType.Normal, stateEffect: true }) {
            Column({ space: MANAGE_ACTION_GAP }) {
              Icon({
                name: 'download',
                iconSize: 24,
                color: this.selectedCount > 0 && this.downloadEnabled ? Theme.TEXT_1 : Theme.TEXT_3,
                strokeWidth: Theme.ICON_STROKE_THIN,
                colorAnimMs: Theme.D_DISABLED
              })
              Text($r('app.string.nas_download_import'))
                .fontSize(Theme.F_AUX)
                .fontColor(this.selectedCount > 0 && this.downloadEnabled ? Theme.TEXT_2 : Theme.TEXT_3)
                .animation({ duration: Theme.D_DISABLED, curve: Theme.EASE })
            }
            .justifyContent(FlexAlign.Center)
          }
          .height(Theme.ACTION_ROW)
          .padding({
            left: MANAGE_DOWNLOAD_PILL_SIDE_PADDING,
            right: MANAGE_DOWNLOAD_PILL_SIDE_PADDING
          })
          .backgroundColor(Color.Transparent)
          .borderRadius(Theme.R_THUMB)
          .enabled(this.selectedCount > 0 && this.downloadEnabled)
          .accessibilityStateDescription(this.selectedCount > 0 && this.downloadEnabled
            ? '' : I18n.t('disabled_a11y'))
          .onClick(() => {
            if (this.selectedCount > 0 && this.downloadEnabled) {
              this.onDownload();
            }
          })
        } else {
          Row({ space: MANAGE_ACTION_GAP }) {
            if (!this.managePlaylists) {
              Button({ type: ButtonType.Normal, stateEffect: true }) {
                Column({ space: MANAGE_ACTION_GAP }) {
                  Icon({
                    name: 'heart',
                    iconSize: 24,
                    color: this.selectedCount > 0 ? Theme.TEXT_1 : Theme.TEXT_3,
                    strokeWidth: Theme.ICON_STROKE_THIN,
                    colorAnimMs: Theme.D_DISABLED
                  })
                  Text($r('app.string.favorite'))
                    .fontSize(Theme.F_AUX)
                    .fontColor(this.selectedCount > 0 ? Theme.TEXT_2 : Theme.TEXT_3)
                    .maxLines(1)
                    .animation({ duration: Theme.D_DISABLED, curve: Theme.EASE })
                }
                .justifyContent(FlexAlign.Center)
              }
              .layoutWeight(1)
              .height(Theme.ACTION_ROW)
              .padding(0)
              .backgroundColor(Color.Transparent)
              .borderRadius(Theme.R_THUMB)
              .enabled(this.selectedCount > 0)
              .accessibilityStateDescription(this.selectedCount > 0 ? '' : I18n.t('disabled_a11y'))
              .onClick(() => {
                if (this.selectedCount > 0) {
                  this.onFavorite();
                }
              })

              Button({ type: ButtonType.Normal, stateEffect: true }) {
                Column({ space: MANAGE_ACTION_GAP }) {
                  Icon({
                    name: this.removeFromPlaylist ? 'remove' : 'add-songlist',
                    iconSize: 24,
                    color: this.selectedCount > 0 ? Theme.TEXT_1 : Theme.TEXT_3,
                    strokeWidth: Theme.ICON_STROKE_THIN,
                    colorAnimMs: Theme.D_DISABLED
                  })
                  Text(this.removeFromPlaylist
                    ? $r('app.string.remove_from_playlist')
                    : $r('app.string.manage_add_playlist_short'))
                    .fontSize(Theme.F_AUX)
                    .fontColor(this.selectedCount > 0 ? Theme.TEXT_2 : Theme.TEXT_3)
                    .maxLines(1)
                    .animation({ duration: Theme.D_DISABLED, curve: Theme.EASE })
                }
                .justifyContent(FlexAlign.Center)
              }
              .layoutWeight(1)
              .height(Theme.ACTION_ROW)
              .padding(0)
              .backgroundColor(Color.Transparent)
              .borderRadius(Theme.R_THUMB)
              .enabled(this.selectedCount > 0)
              .accessibilityText(this.removeFromPlaylist
                ? $r('app.string.remove_from_playlist')
                : $r('app.string.add_to_playlist'))
              .accessibilityStateDescription(this.selectedCount > 0 ? '' : I18n.t('disabled_a11y'))
              .onClick(() => {
                if (this.selectedCount > 0) {
                  if (this.removeFromPlaylist) {
                    this.onRemoveFromPlaylist();
                  } else {
                    this.onAddToPlaylist();
                  }
                }
              })

              if (this.cloudUploadAvailable || this.nasConnectionCount > 0) {
                Button({ type: ButtonType.Normal, stateEffect: true }) {
                  Column({ space: MANAGE_ACTION_GAP }) {
                    Icon({
                      name: this.uploadIconName(),
                      iconSize: UPLOAD_MENU_ICON_SIZE,
                      color: this.uploadEnabled() ? Theme.TEXT_1 : Theme.TEXT_3,
                      strokeWidth: Theme.ICON_STROKE_THIN,
                      colorAnimMs: Theme.D_DISABLED
                    })
                    Text($r('app.string.manage_upload_short'))
                      .fontSize(Theme.F_AUX)
                      .fontColor(this.uploadEnabled() ? Theme.TEXT_2 : Theme.TEXT_3)
                      .animation({ duration: Theme.D_DISABLED, curve: Theme.EASE })
                      .maxLines(1)
                  }
                  .justifyContent(FlexAlign.Center)
                }
                .layoutWeight(1)
                .height(Theme.ACTION_ROW)
                .padding(0)
                .backgroundColor(Color.Transparent)
                .borderRadius(Theme.R_THUMB)
                .enabled(this.uploadEnabled())
                .accessibilityText($r('app.string.manage_upload_short'))
                .accessibilityLevel('yes')
                .accessibilityStateDescription(this.uploadEnabled() ? '' : I18n.t('disabled_a11y'))
                .onClick(() => {
                  this.handleUploadTap();
                })
              }

              Button({ type: ButtonType.Normal, stateEffect: true }) {
                Column({ space: MANAGE_ACTION_GAP }) {
                  Icon({
                    name: 'block',
                    iconSize: 24,
                    color: Theme.DANGER,
                    strokeWidth: Theme.ICON_STROKE_THIN
                  })
                  Text($r('app.string.block'))
                    .fontSize(Theme.F_AUX)
                    .fontColor(Theme.DANGER)
                    .maxLines(1)
                }
                .justifyContent(FlexAlign.Center)
              }
              .layoutWeight(1)
              .height(Theme.ACTION_ROW)
              .padding(0)
              .backgroundColor(Color.Transparent)
              .borderRadius(Theme.R_THUMB)
              .enabled(this.selectedCount > 0)
              .accessibilityStateDescription(this.selectedCount > 0 ? '' : I18n.t('disabled_a11y'))
              .opacity(this.selectedCount > 0 ? 1 : DISABLED_ACTION_OPACITY)
              .animation({ duration: Theme.D_DISABLED, curve: Theme.EASE })
              .onClick(() => {
                if (this.selectedCount > 0) {
                  this.onBlock();
                }
              })
            }

            this.DeleteAction()
          }
          .width('100%')
        }
      }
      .width(this.downloadMode
        ? 'auto'
        : (this.managePlaylists || this.connectionMode ? MANAGE_PLAYLIST_PILL_WIDTH : '100%'))
      .constraintSize({
        minWidth: this.downloadMode ? MANAGE_DOWNLOAD_PILL_MIN_WIDTH : 0,
        maxWidth: MINI_PLAYER_MAX_WIDTH
      })
      .height(Theme.MINI_PLAYER_HEIGHT)
      .padding(MANAGE_ACTION_PADDING)
      .borderRadius(Theme.MINI_PLAYER_RADIUS)
      .clip(true)
      // 与迷你播放器保持一致：系统 backgroundEffect 玻璃，无自绘底色/描边/阴影
      .backgroundEffect({
        radius: VisualLevel.glassBlur(),
        saturation: PLAYER_GLASS_SATURATION,
        brightness: PLAYER_GLASS_BRIGHTNESS,
        color: Theme.WHITE_08
      })
    }
    // 与迷你播放器一致：全宽外层 + 内容最大宽度；歌单/连接管理保持紧凑胶囊，
    // NAS 目录管理态“下载并导入”使用内容自适应胶囊（最小宽度 MANAGE_DOWNLOAD_PILL_MIN_WIDTH）。
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .padding({
      left: Theme.PAGE_PADDING,
      right: Theme.PAGE_PADDING,
      bottom: LIST_BOTTOM_PADDING
    })
    .position({ x: 0, y: '100%' })
    .translate({ y: -MINI_PLAYER_LIFT })
    .transition(TransitionEffect.OPACITY.animation({
      duration: Theme.D_TRANSITION,
      curve: Theme.EASE
    }))
  }
}
