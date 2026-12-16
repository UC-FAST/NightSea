import { Theme } from '../common/Theme';
import { Icon } from '../common/Icons';
import {
  UploadTargetKind,
  resolveUploadTargetKind,
  uploadTargetIconName
} from '../common/library/UploadTargetRules';

const ICON_BUTTON_SIZE: number = 44;
const ICON_VISUAL_SIZE: number = 22;
const ICON_GAP: number = 4;
const MENU_PADDING: number = 6;

@ComponentV2
export struct PlayerMenu {
  @Param canUpload: boolean = false;
  /** 存在已保存 NAS 连接且当前为本地可上传歌曲时显示「上传到 NAS」。 */
  @Param canUploadNas: boolean = false;
  /** 在线播放仅支持下载导入与歌曲信息，隐藏本地专属菜单项。 */
  @Param onlineOnly: boolean = false;
  @Event onAddToPlaylist: () => void = () => {
  };
  @Event onShare: () => void = () => {
  };
  @Event onUpload: () => void = () => {
  };
  @Event onUploadNas: () => void = () => {
  };
  @Event onUploadMenu: (cloudEnabled: boolean, nasEnabled: boolean) => void = () => {
  };
  @Event onDownloadImport: () => void = () => {
  };
  @Event onInfo: () => void = () => {
  };

  private uploadTargetKind(): UploadTargetKind {
    if (this.onlineOnly) {
      return UploadTargetKind.NONE;
    }
    return resolveUploadTargetKind(this.canUpload, this.canUploadNas);
  }

  private uploadTargetLabel(kind: UploadTargetKind): Resource {
    if (kind === UploadTargetKind.CLOUD) {
      return $r('app.string.cloud_audio_upload_to_cloud');
    }
    if (kind === UploadTargetKind.NAS) {
      return $r('app.string.nas_upload_song');
    }
    return $r('app.string.manage_upload_short');
  }

  private handleUploadTap(): void {
    const kind: UploadTargetKind = this.uploadTargetKind();
    if (kind === UploadTargetKind.CLOUD) {
      this.onUpload();
      return;
    }
    if (kind === UploadTargetKind.NAS) {
      this.onUploadNas();
      return;
    }
    if (kind === UploadTargetKind.BOTH) {
      this.onUploadMenu(this.canUpload, this.canUploadNas);
    }
  }

  @Builder
  MenuIcon(iconName: string, label: Resource, onTap: () => void) {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Icon({
        name: iconName,
        iconSize: ICON_VISUAL_SIZE,
        color: Theme.TEXT_1,
        strokeWidth: Theme.ICON_STROKE_THIN
      })
    }
    .width(ICON_BUTTON_SIZE)
    .height(ICON_BUTTON_SIZE)
    .padding(0)
    .borderRadius(Theme.R_FULL)
    .backgroundColor(Color.Transparent)
    .accessibilityText(label)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityLevel('yes')
    .accessibilityGroup(true)
    .onClick(() => {
      onTap();
    })
  }

  build() {
    Row({ space: ICON_GAP }) {
      if (this.onlineOnly) {
        this.MenuIcon('download', $r('app.string.webdav_download_import'), () => {
          this.onDownloadImport();
        })
      } else {
        this.MenuIcon('add-songlist', $r('app.string.add_to_playlist'), () => {
          this.onAddToPlaylist();
        })
        this.MenuIcon('share', $r('app.string.share_song'), () => {
          this.onShare();
        })
        if (this.uploadTargetKind() !== UploadTargetKind.NONE) {
          this.MenuIcon(uploadTargetIconName(this.uploadTargetKind()),
            this.uploadTargetLabel(this.uploadTargetKind()), () => {
              this.handleUploadTap();
            })
        }
      }
      this.MenuIcon('info', $r('app.string.song_info'), () => {
        this.onInfo();
      })
    }
    .padding({
      left: MENU_PADDING,
      right: MENU_PADDING,
      top: MENU_PADDING,
      bottom: MENU_PADDING
    })
    .alignItems(VerticalAlign.Center)
  }
}
