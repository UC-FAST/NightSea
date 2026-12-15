import { I18n } from '../../common/I18n';
import { Theme } from '../../common/Theme';
import { VisualLevel } from '../../common/VisualLevel';
import { Icon } from '../../common/Icons';
import {
  DISABLED_ACTION_OPACITY, ENGLISH_ADD_PLAYLIST_WEIGHT, LIST_BOTTOM_PADDING, MANAGE_ACTION_GAP,
  MANAGE_ACTION_PADDING, MANAGE_DOWNLOAD_PILL_WIDTH, MANAGE_PLAYLIST_PILL_WIDTH, MINI_PLAYER_LIFT,
  MINI_PLAYER_MAX_WIDTH, PLAYER_GLASS_BRIGHTNESS, PLAYER_GLASS_SATURATION
} from '../../common/library/LibraryConstants';
import {
  ManageUploadAction,
  resolveManageUploadAction
} from '../../common/library/ManageUploadRules';

const UPLOAD_MENU_ICON_BUTTON_SIZE: number = 44;
const UPLOAD_MENU_ICON_SIZE: number = 22;
const UPLOAD_MENU_ICON_GAP: number = 4;
const UPLOAD_MENU_PADDING: number = 6;

@ComponentV2
export struct ManageBar {
  @Param selectedCount: number = 0;
  @Param managePlaylists: boolean = false;
  @Param removeFromPlaylist: boolean = false;
  /** 已登录且云同步开启时才显示批量上传。 */
  @Param cloudUploadAvailable: boolean = false;
  /** 选中项中仅本地可上传的数量；为 0 时上传按钮置灰。 */
  @Param cloudUploadableCount: number = 0;
  /** 存在已保存 NAS 连接时显示「上传NAS」。 */
  @Param nasUploadAvailable: boolean = false;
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
  @Event onUploadCloud: () => void = () => {};
  @Event onUploadNas: () => void = () => {};
  @Event onRemoveFromPlaylist: () => void = () => {};
  @Event onBlock: () => void = () => {};
  @Event onDelete: () => void = () => {};
  @Local private uploadMenuVisible: boolean = false;

  aboutToDisappear(): void {
    this.uploadMenuVisible = false;
  }

  @Monitor('cloudUploadableCount', 'nasUploadableCount', 'cloudUploadAvailable', 'nasUploadAvailable',
    'selectedCount')
  onUploadOptionsChanged(): void {
    this.uploadMenuVisible = false;
  }

  private uploadAction(): ManageUploadAction {
    return resolveManageUploadAction(this.cloudUploadAvailable, this.cloudUploadableCount,
      this.nasUploadAvailable, this.nasUploadableCount);
  }

  private uploadEnabled(): boolean {
    return this.uploadAction() !== ManageUploadAction.NONE;
  }

  private cloudUploadEnabled(): boolean {
    return this.cloudUploadAvailable && this.cloudUploadableCount > 0;
  }

  private nasUploadEnabled(): boolean {
    return this.nasUploadAvailable && this.nasUploadableCount > 0;
  }

  private handleUploadTap(): void {
    const action: ManageUploadAction = this.uploadAction();
    if (action === ManageUploadAction.NONE) {
      return;
    }
    if (action === ManageUploadAction.OPEN_MENU) {
      this.uploadMenuVisible = true;
      return;
    }
    if (action === ManageUploadAction.DIRECT_CLOUD) {
      this.onUploadCloud();
      return;
    }
    this.onUploadNas();
  }

  private closeUploadMenu(action: () => void): void {
    this.uploadMenuVisible = false;
    action();
  }

  @Builder
  CloudUploadMenuItem() {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Icon({
        name: 'cloud-arrow-up',
        iconSize: UPLOAD_MENU_ICON_SIZE,
        color: this.cloudUploadEnabled() ? Theme.TEXT_1 : Theme.TEXT_3,
        strokeWidth: Theme.ICON_STROKE_THIN
      })
    }
    .width(UPLOAD_MENU_ICON_BUTTON_SIZE)
    .height(UPLOAD_MENU_ICON_BUTTON_SIZE)
    .padding(0)
    .borderRadius(Theme.R_FULL)
    .backgroundColor(Color.Transparent)
    .opacity(this.cloudUploadEnabled() ? 1 : DISABLED_ACTION_OPACITY)
    .accessibilityText($r('app.string.cloud_audio_upload_to_cloud'))
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityLevel('yes')
    .accessibilityGroup(true)
    .accessibilityStateDescription(this.cloudUploadEnabled() ? '' : I18n.t('disabled_a11y'))
    .onClick(() => {
      if (!this.cloudUploadEnabled()) {
        return;
      }
      this.closeUploadMenu(() => {
        this.onUploadCloud();
      });
    })
  }

  @Builder
  NasUploadMenuItem() {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Icon({
        name: 'externaldrive-3',
        iconSize: UPLOAD_MENU_ICON_SIZE,
        color: this.nasUploadEnabled() ? Theme.TEXT_1 : Theme.TEXT_3,
        strokeWidth: Theme.ICON_STROKE_THIN
      })
    }
    .width(UPLOAD_MENU_ICON_BUTTON_SIZE)
    .height(UPLOAD_MENU_ICON_BUTTON_SIZE)
    .padding(0)
    .borderRadius(Theme.R_FULL)
    .backgroundColor(Color.Transparent)
    .opacity(this.nasUploadEnabled() ? 1 : DISABLED_ACTION_OPACITY)
    .accessibilityText($r('app.string.nas_upload_song'))
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityLevel('yes')
    .accessibilityGroup(true)
    .accessibilityStateDescription(this.nasUploadEnabled() ? '' : I18n.t('disabled_a11y'))
    .onClick(() => {
      if (!this.nasUploadEnabled()) {
        return;
      }
      this.closeUploadMenu(() => {
        this.onUploadNas();
      });
    })
  }

  @Builder
  UploadMenuBuilder() {
    Row({ space: UPLOAD_MENU_ICON_GAP }) {
      if (this.cloudUploadAvailable) {
        this.CloudUploadMenuItem()
      }
      if (this.nasUploadAvailable) {
        this.NasUploadMenuItem()
      }
    }
    .padding(UPLOAD_MENU_PADDING)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  DeleteAction() {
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
    }
    .layoutWeight(1)
    .height(Theme.ACTION_ROW)
    .justifyContent(FlexAlign.Center)
    .borderRadius(Theme.R_THUMB)
    .accessibilityStateDescription(this.selectedCount > 0 ? '' : I18n.t('disabled_a11y'))
    .opacity(this.selectedCount > 0 ? 1 : DISABLED_ACTION_OPACITY)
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
          Column({ space: MANAGE_ACTION_GAP }) {
            Icon({
              name: 'download',
              iconSize: 24,
              color: this.selectedCount > 0 && this.downloadEnabled ? Theme.TEXT_1 : Theme.TEXT_3,
              strokeWidth: Theme.ICON_STROKE_THIN
            })
            Text($r('app.string.webdav_download_import'))
              .fontSize(Theme.F_AUX)
              .fontColor(this.selectedCount > 0 && this.downloadEnabled ? Theme.TEXT_2 : Theme.TEXT_3)
          }
          .width('100%')
          .height(Theme.ACTION_ROW)
          .justifyContent(FlexAlign.Center)
          .borderRadius(Theme.R_THUMB)
          .accessibilityStateDescription(this.selectedCount > 0 && this.downloadEnabled
            ? '' : I18n.t('disabled_a11y'))
          .opacity(this.selectedCount > 0 && this.downloadEnabled ? 1 : DISABLED_ACTION_OPACITY)
          .onClick(() => {
            if (this.selectedCount > 0 && this.downloadEnabled) {
              this.onDownload();
            }
          })
        } else {
          Row({ space: MANAGE_ACTION_GAP }) {
            if (!this.managePlaylists) {
            Column({ space: MANAGE_ACTION_GAP }) {
              Icon({
                name: 'heart',
                iconSize: 24,
                color: this.selectedCount > 0 ? Theme.TEXT_1 : Theme.TEXT_3,
                strokeWidth: Theme.ICON_STROKE_THIN
              })
              Text($r('app.string.favorite'))
                .fontSize(Theme.F_AUX)
                .fontColor(this.selectedCount > 0 ? Theme.TEXT_2 : Theme.TEXT_3)
            }
            .layoutWeight(1)
            .height(Theme.ACTION_ROW)
            .justifyContent(FlexAlign.Center)
            .borderRadius(Theme.R_THUMB)
            .accessibilityStateDescription(this.selectedCount > 0 ? '' : I18n.t('disabled_a11y'))
            .onClick(() => {
              if (this.selectedCount > 0) {
                this.onFavorite();
              }
            })

            Column({ space: MANAGE_ACTION_GAP }) {
              Icon({
                name: this.removeFromPlaylist ? 'remove' : 'add-songlist',
                iconSize: 24,
                color: this.selectedCount > 0 ? Theme.TEXT_1 : Theme.TEXT_3,
                strokeWidth: Theme.ICON_STROKE_THIN
              })
              Text(this.removeFromPlaylist
                ? $r('app.string.remove_from_playlist')
                : $r('app.string.add_to_playlist'))
                .fontSize(Theme.F_AUX)
                .fontColor(this.selectedCount > 0 ? Theme.TEXT_2 : Theme.TEXT_3)
            }
            .layoutWeight(this.removeFromPlaylist ? 1 : (I18n.isEnglish() ? ENGLISH_ADD_PLAYLIST_WEIGHT : 1))
            .height(Theme.ACTION_ROW)
            .justifyContent(FlexAlign.Center)
            .borderRadius(Theme.R_THUMB)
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

            if (this.cloudUploadAvailable || this.nasUploadAvailable) {
              Column({ space: MANAGE_ACTION_GAP }) {
                Icon({
                  name: 'upload',
                  iconSize: 24,
                  color: this.uploadEnabled() ? Theme.TEXT_1 : Theme.TEXT_3,
                  strokeWidth: Theme.ICON_STROKE_THIN
                })
                Text($r('app.string.manage_upload_short'))
                  .fontSize(Theme.F_AUX)
                  .fontColor(this.uploadEnabled() ? Theme.TEXT_2 : Theme.TEXT_3)
                  .maxLines(1)
              }
              .layoutWeight(1)
              .height(Theme.ACTION_ROW)
              .justifyContent(FlexAlign.Center)
              .borderRadius(Theme.R_THUMB)
              .accessibilityText($r('app.string.manage_upload_short'))
              .accessibilityRole(AccessibilityRoleType.BUTTON)
              .accessibilityLevel('yes')
              .accessibilityStateDescription(this.uploadEnabled() ? '' : I18n.t('disabled_a11y'))
              .opacity(this.uploadEnabled() ? 1 : DISABLED_ACTION_OPACITY)
              .onClick(() => {
                this.handleUploadTap();
              })
              .bindPopup(this.uploadMenuVisible, {
                builder: this.UploadMenuBuilder,
                placement: Placement.Top,
                enableArrow: false,
                autoCancel: true,
                mask: true,
                popupColor: Theme.CARD_SOLID,
                backgroundBlurStyle: BlurStyle.NONE,
                radius: Theme.R_CARD,
                shadow: ShadowStyle.OUTER_DEFAULT_MD,
                targetSpace: 8,
                focusable: true,
                onStateChange: (event: PopupStateChangeParam) => {
                  this.uploadMenuVisible = event.isVisible;
                }
              })
            }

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
            }
            .layoutWeight(1)
            .height(Theme.ACTION_ROW)
            .justifyContent(FlexAlign.Center)
            .borderRadius(Theme.R_THUMB)
            .accessibilityStateDescription(this.selectedCount > 0 ? '' : I18n.t('disabled_a11y'))
            .opacity(this.selectedCount > 0 ? 1 : DISABLED_ACTION_OPACITY)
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
        ? MANAGE_DOWNLOAD_PILL_WIDTH
        : (this.managePlaylists || this.connectionMode ? MANAGE_PLAYLIST_PILL_WIDTH : '100%'))
      .constraintSize({ maxWidth: MINI_PLAYER_MAX_WIDTH })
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
    // NAS 单一下载操作也使用紧凑胶囊（MANAGE_DOWNLOAD_PILL_WIDTH）。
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
