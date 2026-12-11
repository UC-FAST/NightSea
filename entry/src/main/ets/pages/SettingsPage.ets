import { AppUiState } from '../viewmodel/AppUiState';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Theme } from '../common/Theme';
import { noteFailure } from '../common/SafeTask';
import { formatBytes } from '../model/Song';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';
import { gripState } from '../viewmodel/GripState';
import { showAppToast } from '../common/Toast';
import { TOAST_DEFAULT_MS } from '../common/Timing';
import { I18n } from '../common/I18n';
import { AccountProfile } from '../model/AccountProfile';
import { resolveWindowWidthVp } from '../common/WindowMetrics';
import { SHEET_SIDE_PADDING, SHEET_TOP_PADDING } from '../common/LayoutConstants';
import { SheetHeader } from '../components/SheetHeader';
import { SettingsCloudController, SettingsCloudHost } from './SettingsCloudController';
import { SettingsPageController, SettingsPanel } from './settings/SettingsPageController';
import {
  CloudSyncSection, GripSection, NotificationSection, PlaybackSection, SettingsSectionTitle,
  StorageSection
} from './settings/SettingsSections';
import {
  SettingsBlockSheet, SettingsCloudAudioSheet, SettingsFolderSheet, SettingsNasSheet
} from './settings/SettingsSheets';

const SETTINGS_MAX_WIDTH: number = 720;
/** 横屏双栏设置页：实际 Sheet 内容宽度达到该值后启用左右分栏。 */
const SETTINGS_TWO_COLUMN_MIN_WIDTH: number = 840;
const SETTINGS_TWO_COLUMN_MAX_WIDTH: number = 1120;
const SETTINGS_COLUMN_GAP: number = 24;
/** 列表末尾留白：最后一项可滚出底部安全区。 */
const SETTINGS_LIST_TRAILING_GAP: number = 40;
/** 主设置与二级页面之间的左右推拉时长。 */
const SETTINGS_PANEL_SLIDE_MS: number = 300;
/** 等 Swiper 离场动画结束后再卸载二级页面，避免退出中途变空白。 */
const SETTINGS_PANEL_CLEAR_DELAY_MS: number = 400;

/**
 * 设置页：屏蔽名单、音乐文件夹与存储（清除缓存）。
 * 不提供歌词相关设置项，歌词字号全应用统一为大字号。
 * 所有改动立即写入 Preferences，重启后保持。
 */
@ComponentV2
export struct SettingsPage {
  @Require @Param vm: PlayerViewModel;
  @Require @Param appState: AppUiState;
  /** 底部系统手势/导航条高度：面板内容据此避开手势条。 */
  @Param safeBottom: number = 0;
  /** 当前窗口宽度（vp）：用于计算 Sheet 实际内容宽度。 */
  @Param windowWidthVp: number = 0;
  @Param landscape: boolean = false;
  @Param languageVersion: number = 0;
  @Param keyboardHeight: number = 0;
  /** 设置半模态内部的二级面板状态。 */
  @Require @Param controller: SettingsPageController;
  @Event onBack: () => void = () => {
  };
  @Local private cacheSize: number = 0;
  @Local private account: AccountProfile = new AccountProfile();
  @Local private accountBusy: boolean = false;
  @Local private syncBusy: boolean = false;
  /** 普通同步完成后进入待命：下一次点击强制上传本机歌单。 */
  @Local private forceUploadArmed: boolean = false;
  /** 手动同步失败后保持强制同步入口，直到同步成功或关闭云同步。 */
  @Local private syncFailed: boolean = false;
  private syncFailedAt: number = 0;
  @Local private syncToggleBusy: boolean = false;
  private cloudController: SettingsCloudController = new SettingsCloudController();
  /** 当前实际显示的二级页面；关闭时延迟清空，保证退出动画完整。 */
  @Local private panelLayer: SettingsPanel = SettingsPanel.NONE;
  /** 首次挂载即带二级页面（导入菜单同步文件夹）时，在 Swiper 出现后无动画定位。 */
  private initialPanelPending: boolean = false;
  private swiperController: SwiperController = new SwiperController();
  private panelClearTimer: number = -1;

  aboutToAppear(): void {
    gripState.ensureSupport();
    this.vm.ensureDesktopLyricSupport();
    this.cacheSize = this.vm.getCacheSize();
    this.cloudController.bind(this.vm, this.buildCloudHost());
    this.cloudController.initialize();
    this.panelLayer = this.controller.panel;
    this.initialPanelPending = this.controller.panel !== SettingsPanel.NONE;
  }

  @Monitor('appState.cloudLastSyncAt')
  private onLastSyncAtChanged(mon?: IMonitor): void {
    this.cloudController.onLastSyncAtChanged();
  }

  @Monitor('controller.panel')
  private onPanelChanged(mon?: IMonitor): void {
    const target: SettingsPanel = this.controller.panel;
    if (target === SettingsPanel.NONE) {
      if (this.panelLayer !== SettingsPanel.NONE) {
        this.swiperController.changeIndex(0, true);
        this.schedulePanelLayerClear();
      }
      return;
    }
    this.cancelPanelLayerClear();
    this.panelLayer = target;
    this.swiperController.changeIndex(1, true);
  }

  private schedulePanelLayerClear(): void {
    this.cancelPanelLayerClear();
    this.panelClearTimer = setTimeout(() => {
      this.panelClearTimer = -1;
      if (this.controller.panel === SettingsPanel.NONE) {
        this.panelLayer = SettingsPanel.NONE;
      }
    }, SETTINGS_PANEL_CLEAR_DELAY_MS);
  }

  private cancelPanelLayerClear(): void {
    if (this.panelClearTimer >= 0) {
      clearTimeout(this.panelClearTimer);
      this.panelClearTimer = -1;
    }
  }

  private layoutWidthVp(): number {
    return resolveWindowWidthVp(this.windowWidthVp, this.getUIContext());
  }

  /** 根 Sheet 的实际宽度：横屏受 SHEET_MAX_WIDTH 限制，竖屏占满窗口。 */
  private sheetWidthVp(): number {
    if (!this.landscape) {
      return this.layoutWidthVp();
    }
    return Math.min(Theme.SHEET_MAX_WIDTH,
      Math.max(0, this.layoutWidthVp() - Theme.SHEET_SIDE_GAP * 2));
  }

  /** 按 Sheet 实际宽度判断是否左右双栏，避免横屏 560vp 窗口被强行分成两列。 */
  private twoColumnSettings(): boolean {
    return this.sheetWidthVp() >= SETTINGS_TWO_COLUMN_MIN_WIDTH;
  }

  private cloudAudioContentWidth(): number {
    return Math.max(0, this.sheetWidthVp() - SHEET_SIDE_PADDING * 2);
  }

  private onCloudAudioChanged(): void {
    this.vm.cloudLibrary.refreshCloudAudioUsage().catch((err: BusinessError) => {
      noteFailure('SettingsPage', 'refreshCloudAudioUsage', err);
    });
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
    this.cancelPanelLayerClear();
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
      message: I18n.t('clear_cache_message'),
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
    Swiper(this.swiperController) {
      this.SettingsMainPage()
      this.SettingsPanelPage()
    }
    .loop(false)
    .indicator(false)
    .disableSwipe(true)
    .duration(SETTINGS_PANEL_SLIDE_MS)
    .curve(Theme.EASE)
    .onAppear(() => {
      if (this.initialPanelPending) {
        this.initialPanelPending = false;
        if (this.controller.panel !== SettingsPanel.NONE) {
          this.swiperController.changeIndex(1, false);
        }
      }
    })
    .width('100%')
    .height('100%')
  }

  @Builder
  SettingsMainPage() {
    Column() {
      this.SettingsHeader()
      this.SettingsList()
    }
    .width('100%')
    .height('100%')
    .padding({ top: SHEET_TOP_PADDING })
  }

  @Builder
  SettingsPanelPage() {
    if (this.panelLayer === SettingsPanel.BLOCKED) {
      SettingsBlockSheet({
        vm: this.vm,
        showBack: true,
        languageVersion: this.languageVersion,
        onClose: () => {
          this.controller.back();
        }
      })
    } else if (this.panelLayer === SettingsPanel.FOLDERS) {
      SettingsFolderSheet({
        vm: this.vm,
        safeBottom: this.safeBottom,
        languageVersion: this.languageVersion,
        showBack: true,
        onClose: () => {
          this.controller.back();
        }
      })
    } else if (this.panelLayer === SettingsPanel.CLOUD_AUDIO) {
      SettingsCloudAudioSheet({
        vm: this.vm,
        appState: this.appState,
        contentWidth: this.cloudAudioContentWidth(),
        safeBottom: this.safeBottom,
        languageVersion: this.languageVersion,
        showBack: true,
        onClose: () => {
          this.controller.back();
          this.onCloudAudioChanged();
        },
        onChanged: () => {
          this.onCloudAudioChanged();
        }
      })
    } else if (this.panelLayer === SettingsPanel.NAS) {
      SettingsNasSheet({
        controller: this.vm.webdavImporter,
        sync: this.vm.webdavSync,
        safeBottom: this.safeBottom,
        keyboardHeight: this.keyboardHeight,
        languageVersion: this.languageVersion,
        onClose: () => {
          this.controller.back();
        }
      })
    } else {
      Column()
        .width('100%')
        .height('100%')
    }
  }

  @Builder
  SettingsHeader() {
    Column() {
      SheetHeader({
        title: $r('app.string.settings'),
        bottomGap: 0,
        onClose: () => {
          this.onBack();
        }
      })
    }
    .width('100%')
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
      SettingsSectionTitle({
        title: $r('app.string.cloud_sync_section'),
        topGap: 0
      })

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
          this.controller.open(SettingsPanel.CLOUD_AUDIO);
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
          this.controller.open(SettingsPanel.BLOCKED);
        }
      })
      NotificationSection({
        onOpen: () => {
          this.vm.openNotificationSettings();
        }
      })
      GripSection()
      StorageSection({
        vm: this.vm,
        cacheSize: this.cacheSize,
        onOpenFolders: () => {
          this.controller.open(SettingsPanel.FOLDERS);
        },
        onOpenNas: () => {
          this.controller.open(SettingsPanel.NAS);
        },
        onClearCache: () => {
          this.confirmClearCache();
        }
      })
      Row().height(SETTINGS_LIST_TRAILING_GAP)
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
        Row().height(SETTINGS_LIST_TRAILING_GAP)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Column() {
        PlaybackSection({
          vm: this.vm,
          firstSection: true,
          onOpenBlocked: () => {
            this.controller.open(SettingsPanel.BLOCKED);
          }
        })
        NotificationSection({
          onOpen: () => {
            this.vm.openNotificationSettings();
          }
        })
        GripSection()
        StorageSection({
          vm: this.vm,
          cacheSize: this.cacheSize,
          onOpenFolders: () => {
            this.controller.open(SettingsPanel.FOLDERS);
          },
          onOpenNas: () => {
            this.controller.open(SettingsPanel.NAS);
          },
          onClearCache: () => {
            this.confirmClearCache();
          }
        })
        Row().height(SETTINGS_LIST_TRAILING_GAP)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .constraintSize({ maxWidth: SETTINGS_TWO_COLUMN_MAX_WIDTH })
    .alignItems(VerticalAlign.Top)
    .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
  }
}
