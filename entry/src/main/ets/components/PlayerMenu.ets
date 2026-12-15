import { Theme } from '../common/Theme';
import { Icon } from '../common/Icons';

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
  @Event onDownloadImport: () => void = () => {
  };
  @Event onInfo: () => void = () => {
  };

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
        if (this.canUpload) {
          this.MenuIcon('cloud-arrow-up', $r('app.string.cloud_audio_upload_song'), () => {
            this.onUpload();
          })
        }
        if (this.canUploadNas) {
          this.MenuIcon('externaldrive-3', $r('app.string.nas_upload_song'), () => {
            this.onUploadNas();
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
