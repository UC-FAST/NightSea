import { AppUiState } from '../viewmodel/AppUiState';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Theme } from '../common/Theme';
import { noteFailure } from '../common/SafeTask';
import { Immersive } from '../common/Immersive';
import { VisualLevel } from '../common/VisualLevel';
import { formatBytes } from '../model/Song';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';
import { gripState } from '../viewmodel/GripState';
import { HeaderActionButton } from '../components/HeaderActionButton';
import { showAppToast } from '../common/Toast';
import { TOAST_DEFAULT_MS } from '../common/Timing';
import { I18n } from '../common/I18n';
import { AccountProfile } from '../model/AccountProfile';
import { resolveWindowHeightVp, resolveWindowWidthVp } from '../common/WindowMetrics';
import { SHEET_SIDE_PADDING } from '../common/LayoutConstants';
import { SettingsCloudController, SettingsCloudHost } from './SettingsCloudController';
import {
  CloudSyncSection, GripSection, NotificationSection, PlaybackSection, SettingsSectionTitle,
  StorageSection
} from './settings/SettingsSections';
import {
  SettingsBlockSheet, SettingsCloudAudioSheet, SettingsFolderSheet
} from './settings/SettingsSheets';

const BLOCK_SHEET_HEIGHT: number = 460;
const FOLDER_SHEET_HEIGHT: number = 520;
const CLOUD_AUDIO_SHEET_HEIGHT: number = 560;
const BLOCK_SHEET_TOP_RESERVE: number = 48;
/** 底部面板按钮的基础下边距；实际值再叠加系统底部安全区。 */
const SETTINGS_SHEET_BOTTOM_PADDING: number = 12;
const SETTINGS_HEADER_HEIGHT: number = 40;
const SETTINGS_BG_SATURATION: number = 1.2;
const SETTINGS_BG_BRIGHTNESS: number = 1.0;
const SETTINGS_MAX_WIDTH: number = 720;
/** 横屏双栏设置页：窗口宽度达到该值后启用左右分栏。 */
const SETTINGS_TWO_COLUMN_MIN_WIDTH: number = 840;
const SETTINGS_TWO_COLUMN_MAX_WIDTH: number = 1120;
const SETTINGS_COLUMN_GAP: number = 24;
const SETTINGS_HEADER_GAP: number = 16;

/**
 * 设置页：屏蔽名单、音乐文件夹与存储（清除缓存）。
 * 不提供歌词相关设置项，歌词字号全应用统一为大字号。
 * 所有改动立即写入 Preferences，重启后保持。
 */
@ComponentV2
export struct SettingsPage {
  @Require @Param vm: PlayerViewModel;
  @Require @Param appState: AppUiState;
  @Param safeTop: number = 44;
  /** 底部系统手势/导航条高度：底部面板据此抬高操作按钮。 */
  @Param safeBottom: number = 0;
  /** 当前窗口宽高（vp）：设置页内 Sheet 不超出窗口。 */
  @Param windowWidthVp: number = 0;
  @Param windowHeightVp: number = 0;
  @Param landscape: boolean = false;
  /** 从导入菜单跳转时，首次进入设置页直接展开音乐文件夹面板。 */
  @Param initialFolderSheet: boolean = false;
  @Param languageVersion: number = 0;
  @Event onBack: () => void = () => {
  };
  @Local private cacheSize: number = 0;
  @Local private showBlockSheet: boolean = false;
  @Local private showFolderSheet: boolean = false;
  @Local private showCloudAudioSheet: boolean = false;
  @Local private account: AccountProfile = new AccountProfile();
  @Local private accountBusy: boolean = false;
  @Local private syncBusy: boolean = false;
  /** 普通同步完成后进入待命：下一次点击强制上传本机歌单。 */
  @Local private forceUploadArmed: boolean = false;
  /** 手动同步失败后保持强制同步入口，直到同步成功或关闭云同步。 */
  @Local private syncFailed: boolean = false;
  private syncFailedAt: number = 0;
  @Local private syncToggleBusy: boolean = false;
  private toggleTouchedAt: number = 0;
  private cloudController: SettingsCloudController = new SettingsCloudController();

  aboutToAppear(): void {
    gripState.ensureSupport();
    this.vm.ensureDesktopLyricSupport();
    this.cacheSize = this.vm.getCacheSize();
    this.cloudController.bind(this.vm, this.buildCloudHost());
    this.cloudController.initialize();
    if (this.initialFolderSheet) {
      this.showFolderSheet = true;
    }
  }

  @Monitor('appState.cloudLastSyncAt')
  private onLastSyncAtChanged(mon?: IMonitor): void {
    this.cloudController.onLastSyncAtChanged();
  }

  private onInitialFolderSheetChanged(): void {
    if (this.initialFolderSheet) {
      this.showFolderSheet = true;
    }
  }

  private layoutWidthVp(): number {
    return resolveWindowWidthVp(this.windowWidthVp, this.getUIContext());
  }

  private layoutHeightVp(): number {
    return resolveWindowHeightVp(this.windowHeightVp, this.getUIContext());
  }

  /** 横屏且窗口足够宽时使用左右双栏，窄窗口与竖屏保持单列。 */
  private twoColumnSettings(): boolean {
    return this.landscape && this.layoutWidthVp() >= SETTINGS_TWO_COLUMN_MIN_WIDTH;
  }

  private blockSheetHeight(): number {
    return Math.max(160,
      Math.min(BLOCK_SHEET_HEIGHT, this.layoutHeightVp() - this.safeTop - BLOCK_SHEET_TOP_RESERVE));
  }

  private folderSheetHeight(): number {
    return Math.max(160,
      Math.min(FOLDER_SHEET_HEIGHT, this.layoutHeightVp() - this.safeTop - BLOCK_SHEET_TOP_RESERVE));
  }

  private cloudAudioSheetHeight(): number {
    return Math.max(160,
      Math.min(CLOUD_AUDIO_SHEET_HEIGHT, this.layoutHeightVp() - this.safeTop - BLOCK_SHEET_TOP_RESERVE));
  }

  private cloudAudioContentWidth(): number {
    return Math.max(0, this.layoutWidthVp() - SHEET_SIDE_PADDING * 2);
  }

  private onCloudAudioChanged(): void {
    this.vm.cloudLibrary.refreshCloudAudioUsage().catch((err: BusinessError) => {
      noteFailure('SettingsPage', 'refreshCloudAudioUsage', err);
    });
  }

  private sheetWidth(): Dimension {
    if (!this.landscape) {
      return '100%';
    }
    return Math.min(Theme.SHEET_MAX_WIDTH,
      Math.max(0, this.layoutWidthVp() - Theme.SHEET_SIDE_GAP * 2));
  }

  private hostContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private buildCloudHost(): SettingsCloudHost {
    return {
      getContext: (): common.UIAbilityContext => this.hostContext(),
      getAccount: (): AccountProfile => this.account,
      setAccount: (account: AccountProfile): void => {
        this.account = account;
      },
      isAccountBusy: (): boolean => this.accountBusy,
      setAccountBusy: (busy: boolean): void => {
        this.accountBusy = busy;
      },
      getSyncBusy: (): boolean => this.syncBusy,
      setSyncBusy: (busy: boolean): void => {
        this.syncBusy = busy;
      },
      isCloudSyncActive: (): boolean => this.appState.cloudSyncActive,
      getCloudSyncEnabled: (): boolean => this.appState.cloudSyncEnabled,
      isForceUploadArmed: (): boolean => this.forceUploadArmed,
      setForceUploadArmed: (armed: boolean): void => {
        this.forceUploadArmed = armed;
      },
      isSyncFailed: (): boolean => this.syncFailed,
      setSyncFailed: (failed: boolean): void => {
        this.syncFailed = failed;
      },
      getSyncFailedAt: (): number => this.syncFailedAt,
      setSyncFailedAt: (at: number): void => {
        this.syncFailedAt = at;
      },
      getLastSyncAt: (): number => this.appState.cloudLastSyncAt,
      isSyncToggleBusy: (): boolean => this.syncToggleBusy,
      setSyncToggleBusy: (busy: boolean): void => {
        this.syncToggleBusy = busy;
      },
      showToast: (message: string, duration: number): void => {
        showAppToast(this.getUIContext(), message, duration);
      },
      requestForceUploadConfirm: (): void => {
        this.confirmForceUploadLocalData();
      }
    };
  }

  private accountTitle(): string {
    if (this.account.isLoggedIn()) {
      return this.account.nickname.length > 0
        ? this.account.nickname
        : I18n.t('account_default_name');
    }
    return I18n.t('account_login');
  }

  private onAccountTap(): void {
    if (this.accountBusy) {
      return;
    }
    if (this.account.isLoggedIn()) {
      this.confirmLogout();
      return;
    }
    this.cloudController.login().catch((err: BusinessError) => {
      noteFailure('SettingsPage', 'login', err);
    });
  }

  private confirmLogout(): void {
    this.getUIContext().showAlertDialog({
      title: I18n.t('account_logout'),
      message: I18n.t('account_logout_message'),
      autoCancel: true,
      primaryButton: {
        value: I18n.t('cancel'),
        action: () => {
        }
      },
      secondaryButton: {
        value: I18n.t('account_logout'),
        fontColor: Theme.DANGER,
        action: () => {
          this.cloudController.logout().catch((err: BusinessError) => {
            noteFailure('SettingsPage', 'logout', err);
          });
        }
      }
    });
  }

  aboutToDisappear(): void {
    this.cloudController.dispose();
  }

  private confirmForceUploadLocalData(): void {
    this.getUIContext().showAlertDialog({
      title: I18n.t('cloud_sync_force_confirm_title'),
      message: I18n.t('cloud_sync_force_confirm_message'),
      autoCancel: true,
      primaryButton: {
        value: I18n.t('cancel'),
        action: () => {
        }
      },
      secondaryButton: {
        value: I18n.t('cloud_sync_force_action'),
        fontColor: Theme.DANGER,
        action: () => {
          this.cloudController.forceUpload().catch((err: BusinessError) => {
            noteFailure('SettingsPage', 'forceUpload', err);
          });
        }
      }
    });
  }

  private confirmClearCache(): void {
    this.getUIContext().showAlertDialog({
      title: I18n.t('clear_cache'),
      message: I18n.t('clear_cache_message', formatBytes(this.cacheSize)),
      primaryButton: {
        value: I18n.t('cancel'),
        action: () => {
        }
      },
      secondaryButton: {
        value: I18n.t('clear'),
        fontColor: Theme.DANGER,
        action: () => {
          const freed: number = this.vm.clearCache();
          this.cacheSize = this.vm.getCacheSize();
          showAppToast(this.getUIContext(), I18n.t('cleared_cache', formatBytes(freed)), TOAST_DEFAULT_MS);
        }
      }
    });
  }

  build() {
    Column() {
      this.SettingsHeader()
      this.SettingsList()

      Row()
        .width(1)
        .height(1)
        .hitTestBehavior(HitTestMode.None)
        .bindSheet($$this.showCloudAudioSheet, this.CloudAudioManagerSheet(), {
          preferType: SheetType.BOTTOM,
          showClose: false,
          dragBar: false,
          width: '100%',
          height: this.cloudAudioSheetHeight(),
          backgroundColor: Theme.BG_ELEV,
          onDisappear: () => {
            this.showCloudAudioSheet = false;
            this.onCloudAudioChanged();
          }
        })

      Row()
        .width(1)
        .height(1)
        .hitTestBehavior(HitTestMode.None)
        .bindSheet($$this.showBlockSheet, this.BlockSheet(), {
          preferType: SheetType.BOTTOM,
          enableOutsideInteractive: false,
          width: this.sheetWidth(),
          height: this.blockSheetHeight(),
          dragBar: false,
          showClose: false,
          backgroundColor: Immersive.isAvailable() ? Color.Transparent : Theme.BG_ELEV,
          systemMaterial: Immersive.sheet(),
          onDisappear: () => {
            this.showBlockSheet = false;
          }
        })

      Row()
        .width(1)
        .height(1)
        .hitTestBehavior(HitTestMode.None)
        .bindSheet($$this.showFolderSheet, this.FolderSheet(), {
          preferType: SheetType.BOTTOM,
          enableOutsideInteractive: false,
          width: this.sheetWidth(),
          height: this.folderSheetHeight(),
          dragBar: false,
          showClose: false,
          backgroundColor: Theme.BG_ELEV,
          onDisappear: () => {
            this.showFolderSheet = false;
          }
        })
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.safeTop })
    // 整页毛玻璃：模糊并提亮底下的封面背景，与播放页/迷你播放器保持同一材质
    .backgroundEffect({
      radius: Theme.isDark ? VisualLevel.backgroundBlur() : 0,
      saturation: Theme.isDark ? SETTINGS_BG_SATURATION : 1,
      brightness: SETTINGS_BG_BRIGHTNESS,
      color: Theme.isDark ? Theme.WHITE_08 : Color.Transparent
    })
  }

  @Builder
  SettingsHeader() {
    Row({ space: SETTINGS_HEADER_GAP }) {
      HeaderActionButton({
        iconName: 'chevron-backward',
        onTap: () => {
          this.onBack();
        }
      })
      Text($r('app.string.settings'))
        .fontSize(Theme.F_PAGE_TITLE)
        .fontWeight(FontWeight.Bold)
        .fontColor(Theme.TEXT_1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }
    .width('100%')
    .height(SETTINGS_HEADER_HEIGHT)
    .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
  }

  @Builder
  SettingsList() {
    Scroll() {
      if (this.twoColumnSettings()) {
        this.SettingsTwoColumn()
      } else {
        this.SettingsSingleColumn()
      }
    }
    .layoutWeight(1)
    .width('100%')
    .scrollBar(BarState.Off)
    .align(Alignment.Top)
  }

  @Builder
  CloudSection() {
    Column() {
      SettingsSectionTitle({ title: $r('app.string.cloud_sync_section') })

      CloudSyncSection({
        vm: this.vm,
        appState: this.appState,
        controller: this.cloudController,
        syncToggleBusy: this.syncToggleBusy,
        accountTitle: this.accountTitle(),
        avatarUri: this.account.avatarUri,
        accountBusy: this.accountBusy,
        loggedIn: this.account.isLoggedIn(),
        onAccountTap: () => {
          this.onAccountTap();
        },
        onForceUpload: () => {
          this.confirmForceUploadLocalData();
        },
        onOpenCloudAudio: () => {
          this.showCloudAudioSheet = true;
        }
      })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  SettingsSingleColumn() {
    Column() {
      this.CloudSection()
      PlaybackSection({
        vm: this.vm,
        onOpenBlocked: () => {
          this.showBlockSheet = true;
        }
      })
      NotificationSection({
        onOpen: () => {
          this.vm.openNotificationSettings();
        }
      })
      if (gripState.supported) {
        GripSection()
      }
      StorageSection({
        vm: this.vm,
        cacheSize: this.cacheSize,
        onOpenFolders: () => {
          this.showFolderSheet = true;
        },
        onClearCache: () => {
          this.confirmClearCache();
        }
      })
      Row().height(SETTINGS_HEADER_HEIGHT)
    }
    .width('100%')
    .constraintSize({ maxWidth: SETTINGS_MAX_WIDTH })
    .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
  }

  @Builder
  SettingsTwoColumn() {
    Row({ space: SETTINGS_COLUMN_GAP }) {
      Column() {
        this.CloudSection()
        Row().height(SETTINGS_HEADER_HEIGHT)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Column() {
        PlaybackSection({
          vm: this.vm,
          onOpenBlocked: () => {
            this.showBlockSheet = true;
          }
        })
        NotificationSection({
          onOpen: () => {
            this.vm.openNotificationSettings();
          }
        })
        if (gripState.supported) {
          GripSection()
        }
        StorageSection({
          vm: this.vm,
          cacheSize: this.cacheSize,
          onOpenFolders: () => {
            this.showFolderSheet = true;
          },
          onClearCache: () => {
            this.confirmClearCache();
          }
        })
        Row().height(SETTINGS_HEADER_HEIGHT)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .constraintSize({ maxWidth: SETTINGS_TWO_COLUMN_MAX_WIDTH })
    .alignItems(VerticalAlign.Top)
    .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
  }

  @Builder
  CloudAudioManagerSheet() {
    SettingsCloudAudioSheet({
      vm: this.vm,
      contentWidth: this.cloudAudioContentWidth(),
      bottomInset: this.safeBottom + SETTINGS_SHEET_BOTTOM_PADDING,
      languageVersion: this.languageVersion,
      onClose: () => {
        this.showCloudAudioSheet = false;
      },
      onChanged: () => {
        this.onCloudAudioChanged();
      }
    })
  }

  @Builder
  BlockSheet() {
    SettingsBlockSheet({
      vm: this.vm,
      languageVersion: this.languageVersion,
      onClose: () => {
        this.showBlockSheet = false;
      }
    })
  }

  @Builder
  FolderSheet() {
    SettingsFolderSheet({
      vm: this.vm,
      safeBottom: this.safeBottom,
      languageVersion: this.languageVersion,
      onClose: () => {
        this.showFolderSheet = false;
      }
    })
  }
}