import { common } from '@kit.AbilityKit';
import { Theme } from '../common/Theme';
import { Immersive } from '../common/Immersive';
import { VisualLevel } from '../common/VisualLevel';
import { formatBytes, Song } from '../model/Song';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';
import { GlassCard } from '../components/GlassCard';
import { Icon } from '../common/Icons';
import { TapButton } from '../components/TapButton';
import { HeaderActionButton } from '../components/HeaderActionButton';
import { SheetHeader } from '../components/SheetHeader';
import { SongActionRow } from '../components/SongActionRow';
import { CloudAudioSheet } from './index/sheets/CloudAudioSheet';
import { showAppToast } from '../common/Toast';
import { TOAST_DEFAULT_MS } from '../common/Timing';
import { I18n } from '../common/I18n';
import { AccountProfile } from '../model/AccountProfile';
import { MusicFolderService } from '../service/MusicFolderService';
import { resolveWindowHeightVp, resolveWindowWidthVp } from '../common/WindowMetrics';
import { SHEET_SIDE_PADDING, SHEET_TOP_PADDING } from '../common/LayoutConstants';
import { SettingsCloudController, SettingsCloudHost } from './SettingsCloudController';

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
const SETTINGS_SECTION_GAP: number = 24;
const SETTINGS_SECTION_BOTTOM_GAP: number = 8;
const SETTINGS_ICON_GAP: number = 6;
const SETTINGS_ACTION_GAP: number = 12;
const SETTINGS_ROW_SIDE_PADDING: number = 12;
const SETTINGS_ROW_VERTICAL_PADDING: number = 6;
const SETTINGS_SHEET_HEADER_GAP: number = 12;
const SETTINGS_SECTION_STACK_GAP: number = 10;
const SETTINGS_BLOCK_LIST_GAP: number = 4;
const ACCOUNT_AVATAR_SIZE: number = 40;
const ACCOUNT_TEXT_GAP: number = 12;
/** 程序化更新 Toggle 也可能触发 onChange；仅接受最近真实触摸产生的切换。 */
const TOGGLE_TOUCH_GUARD_MS: number = 1500;

@Component
struct FolderSongCount {
  @ObjectLink vm: PlayerViewModel;
  @Prop uri: string = '';
  @StorageProp('folderSyncVersion') private folderSyncVersionMirror: number = 0;
  @StorageProp('libraryVersion') private libraryVersionMirror: number = 0;

  private liveCount(): number {
    if (this.folderSyncVersionMirror < 0 || this.libraryVersionMirror < 0) {
      return 0;
    }
    if (this.vm.folderSyncing && this.vm.folderSyncUri === this.uri && this.vm.folderSyncScanned > 0) {
      return this.vm.folderSyncBaseCount + this.vm.folderSyncAddedCount;
    }
    return this.vm.musicFolders.folderSongCount(this.uri);
  }

  build() {
    Text(I18n.plural('song_count_short', this.liveCount()))
      .fontSize(Theme.F_AUX)
      .fontColor(Theme.TEXT_3)
      .margin({ left: 8, right: 4 })
  }
}

/**
 * 设置页：屏蔽名单、音乐文件夹与存储（清除缓存）。
 * 不提供歌词相关设置项，歌词字号全应用统一为大字号。
 * 所有改动立即写入 Preferences，重启后保持。
 */
@Component
export struct SettingsPage {
  @ObjectLink vm: PlayerViewModel;
  @Prop safeTop: number = 44;
  /** 底部系统手势/导航条高度：底部面板据此抬高操作按钮。 */
  @Prop safeBottom: number = 0;
  /** 当前窗口宽高（vp）：设置页内 Sheet 不超出窗口。 */
  @Prop windowWidthVp: number = 0;
  @Prop windowHeightVp: number = 0;
  @Prop landscape: boolean = false;
  /** 从导入菜单跳转时，首次进入设置页直接展开音乐文件夹面板。 */
  @Prop @Watch('onInitialFolderSheetChanged') initialFolderSheet: boolean = false;
  @StorageProp('languageVersion') private languageVersion: number = 0;
  @StorageProp('cloudAudioCount') private cloudAudioCount: number = 0;
  @StorageProp('cloudAudioBytes') private cloudAudioBytes: number = 0;
  @StorageProp('blockedVersion') private blockedVersionMirror: number = 0;
  /** 文件夹列表版本镜像：添加/移除后建立弹层 UI 依赖。 */
  @StorageProp('folderUrisVersion') private folderUrisVersionMirror: number = 0;
  /** 文件夹同步状态版本镜像：开始/结束/进度变化后建立 UI 依赖。 */
  @StorageProp('folderSyncVersion') private folderSyncVersionMirror: number = 0;
  @StorageProp('coverVersion') private coverVersionMirror: number = 0;
  onBack: () => void = () => {
  };
  @State private cacheSize: number = 0;
  @State private showBlockSheet: boolean = false;
  @State private showFolderSheet: boolean = false;
  @State private showCloudAudioSheet: boolean = false;
  @State private account: AccountProfile = new AccountProfile();
  @State private accountBusy: boolean = false;
  @State private syncBusy: boolean = false;
  @StorageProp('cloudSyncActive') private cloudSyncActive: boolean = false;
  /** 普通同步完成后进入待命：下一次点击强制上传本机歌单。 */
  @State private forceUploadArmed: boolean = false;
  /** 手动同步失败后保持强制同步入口，直到同步成功或关闭云同步。 */
  @State private syncFailed: boolean = false;
  private syncFailedAt: number = 0;
  @StorageProp('cloudLastSyncAt') @Watch('onLastSyncAtChanged') private lastSyncAt: number = 0;
  @StorageProp('cloudSyncEnabled') private cloudSyncEnabled: boolean = false;
  /** 云同步状态是否已成功读取；未读取时显示 loading，不能把未知当成关闭。 */
  @StorageProp('cloudSyncStateLoaded') private cloudSyncStateLoaded: boolean = false;
  @State private syncToggleBusy: boolean = false;
  private toggleTouchedAt: number = 0;
  private cloudController: SettingsCloudController = new SettingsCloudController();

  aboutToAppear(): void {
    this.cacheSize = this.vm.getCacheSize();
    this.cloudController.bind(this.vm, this.buildCloudHost());
    this.cloudController.initialize();
    if (this.initialFolderSheet) {
      this.showFolderSheet = true;
    }
  }

  private onLastSyncAtChanged(): void {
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

  /** 屏蔽名单当前歌曲；读取屏蔽版本镜像建立 UI 依赖，全部恢复/单曲恢复后立即刷新。 */
  private blockedSongsForUi(): Song[] {
    if (this.blockedVersionMirror < 0) {
      return [];
    }
    return this.vm.blocklist.blockedSongs();
  }

  /** 文件夹列表；读取版本镜像建立 UI 依赖，添加/移除后立即刷新。 */
  private folderUrisForUi(): string[] {
    const version: number = this.folderUrisVersionMirror;
    return version >= 0 ? this.vm.folderUris : [];
  }

  /** 文件夹同步状态；读取版本镜像建立 UI 依赖，loading 与摘要同步刷新。 */
  private isFolderSyncingForUi(): boolean {
    if (this.folderSyncVersionMirror < 0) {
      return false;
    }
    return this.vm.folderSyncing;
  }

  private onCloudAudioChanged(): void {
    this.vm.cloudLibrary.refreshCloudAudioUsage().catch(() => {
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
      isCloudSyncActive: (): boolean => this.cloudSyncActive,
      getCloudSyncEnabled: (): boolean => this.cloudSyncEnabled,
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
      getLastSyncAt: (): number => this.lastSyncAt,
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
    this.cloudController.login().catch(() => {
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
          this.cloudController.logout().catch(() => {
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
          this.cloudController.forceUpload().catch(() => {
          });
        }
      }
    });
  }

  private folderSummary(): string {
    if (this.isFolderSyncingForUi()) {
      if (this.vm.folderSyncScanned > 0) {
        return I18n.t('sync_song_progress', this.vm.folderSyncProcessed, this.vm.folderSyncScanned);
      }
      return I18n.t('syncing');
    }
    const uris: string[] = this.folderUrisForUi();
    if (uris.length === 0) {
      return I18n.t('folder_not_selected');
    }
    return I18n.plural('folder_count', uris.length);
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

  private folderActionsEnabled(): boolean {
    return !this.isFolderSyncingForUi() && !this.vm.isImporting;
  }

  private canSyncAll(): boolean {
    return this.folderUrisForUi().length > 0 && this.folderActionsEnabled();
  }

  private syncAllLabel(): string {
    if (this.isFolderSyncingForUi()) {
      let label: string = this.vm.folderSyncTotal > 1
        ? I18n.t('syncing_progress', this.vm.folderSyncIndex, this.vm.folderSyncTotal)
        : I18n.t('syncing');
      if (this.vm.folderSyncScanned > 0) {
        label += `${I18n.t('sync_progress_separator')}` +
          `${I18n.t('sync_song_progress', this.vm.folderSyncProcessed, this.vm.folderSyncScanned)}`;
      }
      return label;
    }
    return I18n.t('sync_all_folders');
  }

  private confirmRemoveFolder(uri: string): void {
    const name: string = MusicFolderService.folderName(uri);
    const count: number = this.vm.musicFolders.folderSongCount(uri);
    if (count === 0) {
      this.getUIContext().showAlertDialog({
        title: I18n.t('remove_music_folder'),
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
            this.removeFolder(uri, name, false);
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
          this.removeFolder(uri, name, false);
        }
      },
      {
        value: I18n.t('remove_folder_and_songs', count),
        fontColor: Theme.DANGER,
        action: () => {
          this.removeFolder(uri, name, true);
        }
      }
    ];
    this.getUIContext().showAlertDialog({
      title: I18n.t('remove_music_folder'),
      message: I18n.t('remove_folder_message_with_songs', name, count),
      autoCancel: true,
      buttons: buttons
    });
  }

  private removeFolder(uri: string, name: string, deleteSongs: boolean): void {
    this.vm.musicFolders.removeMusicFolder(uri, deleteSongs).then(() => {
      showAppToast(this.getUIContext(), I18n.t('folder_removed', name), TOAST_DEFAULT_MS);
    }).catch(() => {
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
      radius: VisualLevel.backgroundBlur(),
      saturation: SETTINGS_BG_SATURATION,
      brightness: SETTINGS_BG_BRIGHTNESS,
      color: Theme.WHITE_08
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
  SettingsSingleColumn() {
    Column() {
      this.AccountSection()
      this.CloudSyncSection()
      this.PlaybackSection()
      this.BlockedSection()
      this.StorageSection()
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
        this.AccountSection()
        this.CloudSyncSection()
        Row().height(SETTINGS_HEADER_HEIGHT)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Column() {
        this.PlaybackSection()
        this.BlockedSection()
        this.StorageSection()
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
  AccountSection() {
    Column() {
      Text($r('app.string.account_section'))
        .fontSize(Theme.F_GROUP_TITLE)
        .fontWeight(FontWeight.Bold)
        .fontColor(Theme.TEXT_3)
        .width('100%')
        .margin({ top: SETTINGS_SECTION_GAP, bottom: SETTINGS_SECTION_BOTTOM_GAP })

      GlassCard() {
        Row({ space: ACCOUNT_TEXT_GAP }) {
          this.AccountAvatar()
          Column() {
            Text(this.accountTitle())
              .fontSize(Theme.F_LIST_TITLE)
              .fontColor(Theme.TEXT_1)
              .width('100%')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          if (this.accountBusy) {
            LoadingProgress()
              .width(20)
              .height(20)
              .color(Theme.ACCENT)
          }
        }
        .width('100%')
        .height(Theme.ROW_SINGLE)
        .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
        .onClick(() => {
          this.onAccountTap();
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  CloudSyncSection() {
    if (this.account.isLoggedIn()) {
      Column() {
        Text($r('app.string.cloud_sync_section'))
          .fontSize(Theme.F_GROUP_TITLE)
          .fontWeight(FontWeight.Bold)
          .fontColor(Theme.TEXT_3)
          .width('100%')
          .margin({ top: SETTINGS_SECTION_GAP, bottom: SETTINGS_SECTION_BOTTOM_GAP })

        GlassCard() {
          Row() {
            this.SettingGlyph('cloud-sync')
            Text($r('app.string.cloud_sync_enable'))
              .fontSize(Theme.F_LIST_TITLE)
              .fontColor(Theme.TEXT_1)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            if (this.cloudSyncStateLoaded) {
              Toggle({ type: ToggleType.Switch, isOn: this.cloudSyncEnabled })
                .selectedColor(Theme.ACCENT)
                .enabled(!this.syncToggleBusy)
                .onTouch((event: TouchEvent) => {
                  if (event.type === TouchType.Down) {
                    this.toggleTouchedAt = Date.now();
                  }
                })
                .onChange((isOn: boolean) => {
                  if (!this.cloudSyncStateLoaded) {
                    return;
                  }
                  // 忽略状态回写/页面重建产生的程序化 onChange，只接受真实触摸。
                  if (Date.now() - this.toggleTouchedAt > TOGGLE_TOUCH_GUARD_MS) {
                    return;
                  }
                  this.cloudController.toggle(isOn).catch(() => {
                  });
                })
            } else {
              LoadingProgress()
                .width(20)
                .height(20)
                .color(Theme.ACCENT)
            }
          }
          .width('100%')
          .height(Theme.ROW_SINGLE)
          .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })

          Row() {
            this.SettingGlyph('refresh')
            Column({ space: 2 }) {
              Text(this.cloudController.syncRowTitle())
                .fontSize(Theme.F_LIST_TITLE)
                .fontColor(Theme.TEXT_1)
                .width('100%')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(this.cloudController.syncRowSubtitle())
                .fontSize(Theme.F_AUX)
                .fontColor(Theme.TEXT_3)
                .width('100%')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Button({ type: ButtonType.Capsule, stateEffect: true }) {
              if (this.cloudController.isSyncRunning()) {
                LoadingProgress()
                  .width(18)
                  .height(18)
                  .color(Theme.ON_ACCENT)
              } else if (this.cloudController.isForceMode()) {
                Icon({ name: 'sync-force', iconSize: 20, color: Theme.ON_ACCENT, strokeWidth: 1.8 })
                  .scale({ x: -1, y: 1 })
              } else {
                Icon({ name: 'refresh', iconSize: 20, color: Theme.ON_ACCENT, strokeWidth: 1.8 })
              }
            }
            .width(36)
            .height(36)
            .padding(0)
            .backgroundColor(Theme.ACCENT)
            .enabled(this.cloudSyncEnabled && !this.cloudController.isSyncRunning())
            .accessibilityText(this.cloudController.isSyncRunning()
              ? I18n.t('syncing')
              : (this.cloudController.isForceMode()
                ? I18n.t('cloud_sync_force_a11y') : I18n.t('cloud_sync_now')))
            .onClick(() => {
              if (this.cloudController.isForceMode()) {
                this.confirmForceUploadLocalData();
                return;
              }
              this.cloudController.syncManually().catch(() => {
              });
            })
          }
          .width('100%')
          .height(Theme.ROW_TWO_LINE)
          .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
          .opacity(this.cloudSyncEnabled ? 1 : 0.45)

          Row() {
            this.SettingGlyph('wifi-transfer')
            Text($r('app.string.cloud_audio_wifi_only'))
              .fontSize(Theme.F_LIST_TITLE)
              .fontColor(Theme.TEXT_1)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            Toggle({ type: ToggleType.Switch, isOn: this.vm.audioWifiOnlyEnabled })
              .selectedColor(Theme.ACCENT)
              .enabled(this.cloudSyncEnabled)
              .onChange((isOn: boolean) => {
                this.vm.cloudAudio.setAudioWifiOnlyEnabled(isOn);
              })
          }
          .width('100%')
          .height(Theme.ROW_SINGLE)
          .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
          .enabled(this.cloudSyncEnabled)
          .opacity(this.cloudSyncEnabled ? 1 : 0.45)

          Row() {
            this.SettingGlyph('cloud-arrow-up')
            Text($r('app.string.cloud_audio_auto_upload_imported'))
              .fontSize(Theme.F_LIST_TITLE)
              .fontColor(Theme.TEXT_1)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            Toggle({ type: ToggleType.Switch, isOn: this.vm.autoUploadImportedEnabled })
              .selectedColor(Theme.ACCENT)
              .enabled(this.cloudSyncEnabled)
              .onChange((isOn: boolean) => {
                this.vm.cloudAudio.setAutoUploadImportedEnabled(isOn);
              })
          }
          .width('100%')
          .height(Theme.ROW_SINGLE)
          .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
          .enabled(this.cloudSyncEnabled)
          .opacity(this.cloudSyncEnabled ? 1 : 0.45)

          Row() {
            this.SettingGlyph('cloud')
            Column({ space: 2 }) {
              Text($r('app.string.cloud_audio_title'))
                .fontSize(Theme.F_LIST_TITLE)
                .fontColor(Theme.TEXT_1)
                .width('100%')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(I18n.t('cloud_audio_usage', this.cloudAudioCount,
                formatBytes(this.cloudAudioBytes)))
                .fontSize(Theme.F_AUX)
                .fontColor(Theme.TEXT_3)
                .width('100%')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Icon({ name: 'chevron-right', iconSize: 18, color: Theme.TEXT_3, strokeWidth: 1.8 })
          }
          .width('100%')
          .height(Theme.ROW_TWO_LINE)
          .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
          .onClick(() => {
            this.showCloudAudioSheet = true;
          })
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  PlaybackSection() {
    Column() {
      Text($r('app.string.playback_section'))
        .fontSize(Theme.F_GROUP_TITLE)
        .fontWeight(FontWeight.Bold)
        .fontColor(Theme.TEXT_3)
        .width('100%')
        .margin({ top: SETTINGS_SECTION_GAP, bottom: SETTINGS_SECTION_BOTTOM_GAP })

      GlassCard() {
        Row() {
          this.SettingGlyph('average_pace')
          Text($r('app.string.volume_balance'))
            .fontSize(Theme.F_LIST_TITLE)
            .fontColor(Theme.TEXT_1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          Toggle({ type: ToggleType.Switch, isOn: this.vm.volumeBalance })
            .selectedColor(Theme.ACCENT)
            .onChange((isOn: boolean) => {
              this.vm.setVolumeBalance(isOn);
            })
        }
        .width('100%')
        .height(Theme.ROW_SINGLE)
        .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  BlockedSection() {
    Column() {
      Text($r('app.string.blocked_section'))
        .fontSize(Theme.F_GROUP_TITLE)
        .fontWeight(FontWeight.Bold)
        .fontColor(Theme.TEXT_3)
        .width('100%')
        .margin({ top: SETTINGS_SECTION_GAP, bottom: SETTINGS_SECTION_BOTTOM_GAP })

      GlassCard() {
        Row() {
          this.SettingGlyph('block')
          Text($r('app.string.blocked_songs'))
            .fontSize(Theme.F_LIST_TITLE)
            .fontColor(Theme.TEXT_1)
          Blank()
          Text(this.blockedSongsForUi().length > 0
            ? I18n.plural('song_count_short', this.blockedSongsForUi().length)
            : I18n.t('none_blocked'))
            .fontSize(Theme.F_SECONDARY)
            .fontColor(Theme.TEXT_2)
            .margin({ right: SETTINGS_ICON_GAP })
          Icon({ name: 'chevron-right', iconSize: 20, color: Theme.TEXT_3 })
        }
        .width('100%')
        .height(Theme.ROW_SINGLE)
        .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
        .onClick(() => {
          this.showBlockSheet = true;
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  StorageSection() {
    Column() {
      Text($r('app.string.storage'))
        .fontSize(Theme.F_GROUP_TITLE)
        .fontWeight(FontWeight.Bold)
        .fontColor(Theme.TEXT_3)
        .width('100%')
        .margin({ top: SETTINGS_SECTION_GAP, bottom: SETTINGS_SECTION_BOTTOM_GAP })

      GlassCard() {
        Row() {
          this.SettingGlyph('folder')
          Text($r('app.string.music_folder'))
            .fontSize(Theme.F_LIST_TITLE)
            .fontColor(Theme.TEXT_1)
          Blank()
          if (this.isFolderSyncingForUi()) {
            LoadingProgress()
              .width(16)
              .height(16)
              .color(Theme.ACCENT)
              .margin({ right: 6 })
          }
          Text(this.folderSummary())
            .fontSize(Theme.F_SECONDARY)
            .fontColor(Theme.TEXT_2)
            .margin({ right: SETTINGS_ICON_GAP })
          Icon({ name: 'chevron-right', iconSize: 20, color: Theme.TEXT_3 })
        }
        .width('100%')
        .height(Theme.ROW_SINGLE)
        .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
        .onClick(() => {
          this.showFolderSheet = true;
        })

        Row() {
          this.SettingGlyph('trash')
          Text($r('app.string.clear_cache'))
            .fontSize(Theme.F_LIST_TITLE)
            .fontColor(Theme.TEXT_1)
          Blank()
          Text(formatBytes(this.cacheSize))
            .fontSize(Theme.F_SECONDARY)
            .fontColor(Theme.TEXT_3)
            .margin({ right: 6 })
          Icon({ name: 'chevron-right', iconSize: 20, color: Theme.TEXT_3 })
        }
        .width('100%')
        .height(Theme.ROW_SINGLE)
        .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
        .onClick(() => {
          this.confirmClearCache();
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  SettingGlyph(name: string) {
    Icon({ name: name, iconSize: 24, color: Theme.TEXT_2, strokeWidth: 1.5 })
      .margin({ right: SETTINGS_ACTION_GAP })
  }

  @Builder
  AccountAvatar() {
    if (this.account.avatarUri.length > 0) {
      Image(this.account.avatarUri)
        .width(ACCOUNT_AVATAR_SIZE)
        .height(ACCOUNT_AVATAR_SIZE)
        .borderRadius(ACCOUNT_AVATAR_SIZE / 2)
        .objectFit(ImageFit.Cover)
        .alt($r('app.media.foreground'))
    } else {
      Stack() {
        Icon({ name: 'person', iconSize: ACCOUNT_AVATAR_SIZE, color: Theme.TEXT_2, strokeWidth: 1.5 })
      }
      .width(ACCOUNT_AVATAR_SIZE)
      .height(ACCOUNT_AVATAR_SIZE)
    }
  }

  @Builder
  BlockRestoreAction() {
    if (this.blockedSongsForUi().length > 0) {
      Text($r('app.string.restore_all'))
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.ACCENT)
        .padding({
          left: SETTINGS_ROW_SIDE_PADDING,
          right: SETTINGS_ROW_SIDE_PADDING,
          top: SETTINGS_ROW_VERTICAL_PADDING,
          bottom: SETTINGS_ROW_VERTICAL_PADDING
        })
        .borderRadius(Theme.R_FULL)
        .backgroundColor(Theme.WHITE_05)
        .onClick(() => {
          this.vm.blocklist.unblockAll();
        })
    }
  }

  @Builder
  CloudAudioManagerSheet() {
    CloudAudioSheet({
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
    Column() {
      SheetHeader({
        title: $r('app.string.blocked_songs'),
        bottomGap: SETTINGS_SHEET_HEADER_GAP,
        onClose: () => {
          this.showBlockSheet = false;
        },
        trailing: (): void => {
          this.BlockRestoreAction()
        }
      })

      if (this.blockedSongsForUi().length === 0) {
        Column({ space: SETTINGS_SECTION_STACK_GAP }) {
          Icon({ name: 'music', iconSize: 40, color: Theme.TEXT_3, strokeWidth: 1.5 })
          Text($r('app.string.blocked_empty'))
            .fontSize(Theme.F_LIST_TITLE)
            .fontColor(Theme.TEXT_2)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: SETTINGS_BLOCK_LIST_GAP }) {
          ForEach(this.blockedSongsForUi(), (song: Song) => {
            ListItem() {
              SongActionRow({
                title: song.title,
                artist: song.artist,
                album: song.album,
                coverPath: song.coverPath,
                coverVersion: this.coverVersionMirror,
                actionIcon: 'close',
                actionAccessibility: I18n.t('restore_playback'),
                onAction: () => {
                  this.vm.blocklist.unblockSong(song.id);
                }
              })
            }
          }, (song: Song) => `${song.id}-${this.languageVersion}`)
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: SHEET_SIDE_PADDING, right: SHEET_SIDE_PADDING, top: SHEET_TOP_PADDING, bottom: 0 })
    .backgroundColor(Theme.BG_ELEV)
  }

  @Builder
  FolderSheet() {
    Column() {
      SheetHeader({
        title: $r('app.string.music_folders'),
        bottomGap: SETTINGS_SHEET_HEADER_GAP,
        onClose: () => {
          this.showFolderSheet = false;
        }
      })

      if (this.folderUrisForUi().length === 0) {
        Column({ space: SETTINGS_SECTION_STACK_GAP }) {
          Icon({ name: 'folder', iconSize: 40, color: Theme.TEXT_3, strokeWidth: 1.5 })
          Text($r('app.string.no_music_folders'))
            .fontSize(Theme.F_LIST_TITLE)
            .fontColor(Theme.TEXT_2)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: SETTINGS_BLOCK_LIST_GAP }) {
          ForEach(this.folderUrisForUi(), (uri: string) => {
            ListItem() {
              Row() {
                this.SettingGlyph('folder')
                Column({ space: 2 }) {
                  Text(MusicFolderService.folderName(uri))
                    .fontSize(Theme.F_LIST_TITLE)
                    .fontColor(Theme.TEXT_1)
                    .width('100%')
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  if (this.isFolderSyncingForUi() && this.vm.folderSyncUri === uri &&
                    this.vm.folderSyncScanned > 0) {
                    Text(I18n.t('sync_song_progress',
                      this.vm.folderSyncProcessed, this.vm.folderSyncScanned))
                      .fontSize(Theme.F_AUX)
                      .fontColor(Theme.ACCENT)
                      .width('100%')
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  } else {
                    Text(MusicFolderService.folderPathLabel(uri))
                      .fontSize(Theme.F_AUX)
                      .fontColor(Theme.TEXT_3)
                      .width('100%')
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                FolderSongCount({ vm: this.vm, uri: uri })

                if (this.isFolderSyncingForUi() && this.vm.folderSyncUri === uri) {
                  Stack() {
                    LoadingProgress()
                      .width(20)
                      .height(20)
                      .color(Theme.ACCENT)
                  }
                  .width(Theme.HIT_SIZE)
                  .height(Theme.HIT_SIZE)
                } else {
                  TapButton({
                    iconName: 'refresh',
                    hitSize: Theme.HIT_SIZE,
                    visualSize: 28,
                    bg: Theme.TRANSPARENT,
                    useMaterial: false,
                    blurBackdrop: false,
                    iconSize: 20,
                    color: Theme.TEXT_2,
                    accessibilityLabel: I18n.t('sync_this_folder'),
                    onTap: () => {
                      if (this.folderActionsEnabled()) {
                        this.vm.folderSync.syncMusicFolder(uri, true);
                      }
                    }
                  })
                    .opacity(this.folderActionsEnabled() ? 1 : 0.4)
                }

                TapButton({
                  iconName: 'close',
                  hitSize: Theme.HIT_SIZE,
                  visualSize: 28,
                  bg: Theme.TRANSPARENT,
                  useMaterial: false,
                  blurBackdrop: false,
                  iconSize: 18,
                  color: Theme.TEXT_3,
                  accessibilityLabel: I18n.t('remove_music_folder'),
                  onTap: () => {
                    if (this.folderActionsEnabled()) {
                      this.confirmRemoveFolder(uri);
                    }
                  }
                })
                  .opacity(this.folderActionsEnabled() ? 1 : 0.4)
              }
              .width('100%')
              .height(Theme.ROW_TWO_LINE)
              .padding({ left: SETTINGS_ROW_SIDE_PADDING, right: SETTINGS_ROW_SIDE_PADDING })
            }
          }, (uri: string) => MusicFolderService.dedupKey(uri))
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }

      Row() {
        Icon({ name: 'plus', iconSize: 20, color: Theme.ACCENT, strokeWidth: 2 })
          .margin({ right: SETTINGS_ACTION_GAP })
        Text($r('app.string.add_music_folder'))
          .fontSize(Theme.F_LIST_TITLE)
          .fontColor(Theme.ACCENT)
        Blank()
      }
      .width('100%')
      .height(Theme.ROW_SINGLE)
      .padding({ left: SETTINGS_ROW_SIDE_PADDING, right: SETTINGS_ROW_SIDE_PADDING })
      .borderRadius(Theme.R_THUMB)
      .opacity(this.folderActionsEnabled() ? 1 : 0.4)
      .onClick(() => {
        if (this.folderActionsEnabled()) {
          this.vm.musicFolders.addMusicFolder();
        }
      })

      Button({ type: ButtonType.Capsule, stateEffect: true }) {
        Row({ space: 8 }) {
          if (this.isFolderSyncingForUi()) {
            LoadingProgress()
              .width(18)
              .height(18)
              .color(Theme.ACCENT)
          } else {
            Icon({ name: 'refresh', iconSize: 18, color: Theme.ACCENT, strokeWidth: 2 })
          }
          Text(this.syncAllLabel())
            .fontSize(Theme.F_SECONDARY)
            .fontColor(Theme.ACCENT)
        }
      }
      .width('100%')
      .height(40)
      .backgroundColor(Theme.ACCENT_LT_GLOW)
      .border({ width: 1, color: Theme.STROKE_ACCENT })
      .opacity(this.folderUrisForUi().length > 0 ? 1 : 0.4)
      .onClick(() => {
        if (this.canSyncAll()) {
          this.vm.folderSync.syncAllMusicFolders(true);
        }
      })
      .margin({ top: 2 })
    }
    .width('100%')
    .height('100%')
    .padding({
      left: SHEET_SIDE_PADDING,
      right: SHEET_SIDE_PADDING,
      top: SHEET_TOP_PADDING,
      bottom: SETTINGS_SHEET_BOTTOM_PADDING + this.safeBottom
    })
    .backgroundColor(Theme.BG_ELEV)
  }
}
