import { BusinessError } from '@kit.BasicServicesKit';
import { SegmentButtonV2Items, TabSegmentButtonV2 } from '@kit.ArkUI';
import { I18n } from '../../common/I18n';
import { Theme } from '../../common/Theme';
import { noteFailure } from '../../common/SafeTask';
import { Icon } from '../../common/Icons';
import { formatBytes } from '../../model/Song';
import { loudnessModeIndex } from '../../model/LoudnessTarget';
import { GlassCard } from '../../components/GlassCard';
import { PlayerViewModel } from '../../viewmodel/PlayerViewModel';
import { AppUiState } from '../../viewmodel/AppUiState';
import { SettingsCloudController } from '../SettingsCloudController';
import { gripIndexFromMode, gripModeFromIndex } from '../../common/GripMode';
import { gripState } from '../../viewmodel/GripState';
import { SettingGlyph } from './SettingGlyph';
import { SettingsRow, SettingsRowHeight, SettingsRowTrailing } from './SettingsRow';

const SECTION_GAP: number = 24;
const SECTION_BOTTOM_GAP: number = 8;
const ACCOUNT_AVATAR_SIZE: number = 40;
const ACCOUNT_TEXT_GAP: number = 12;

/** 设置页分组标题。 */
@ComponentV2
export struct SettingsSectionTitle {
  @Param title: ResourceStr = '';
  /** 首个分组传 0 可紧贴标题栏；其余分组保持默认 SECTION_GAP。 */
  @Param topGap: number = SECTION_GAP;

  build() {
    Text(this.title)
      .fontSize(Theme.F_GROUP_TITLE)
      .fontWeight(FontWeight.Bold)
      .fontColor(Theme.TEXT_3)
      .width('100%')
      .margin({ top: this.topGap, bottom: SECTION_BOTTOM_GAP })
  }
}

/** 云同步分组：账号、开关、手动同步、云端音频设置入口。 */
@ComponentV2
export struct CloudSyncSection {
  @Require @Param vm: PlayerViewModel;
  @Require @Param appState: AppUiState;
  @Require @Param controller: SettingsCloudController;
  @Param syncToggleBusy: boolean = false;
  @Event onForceUpload: () => void = () => {
  };
  @Event onOpenCloudAudio: () => void = () => {
  };
  @Param accountTitle: string = '';
  @Param avatarUri: string = '';
  @Param accountBusy: boolean = false;
  @Param loggedIn: boolean = false;
  @Event onAccountTap: () => void = () => {
  };

  @Builder
  Avatar() {
    if (this.avatarUri.length > 0) {
      Image(this.avatarUri)
        .width(ACCOUNT_AVATAR_SIZE)
        .height(ACCOUNT_AVATAR_SIZE)
        .borderRadius(ACCOUNT_AVATAR_SIZE / 2)
        .objectFit(ImageFit.Cover)
        .alt($r('app.media.foreground'))
        .accessibilityLevel('no')
    } else {
      Stack() {
        Icon({ name: 'person', iconSize: ACCOUNT_AVATAR_SIZE, color: Theme.TEXT_2, strokeWidth: Theme.ICON_STROKE_THIN })
      }
      .width(ACCOUNT_AVATAR_SIZE)
      .height(ACCOUNT_AVATAR_SIZE)
      .accessibilityLevel('no')
    }
  }

  @Builder
  SyncAction() {
    Button({ type: ButtonType.Capsule, stateEffect: true }) {
      if (this.controller.isSyncRunning()) {
        LoadingProgress()
          .width(Theme.SPINNER_SIZE_SMALL)
          .height(Theme.SPINNER_SIZE_SMALL)
          .color(Theme.ON_ACCENT)
      } else if (this.controller.isForceMode()) {
        Icon({
          name: 'sync-force',
          iconSize: Theme.ACTION_ICON,
          color: Theme.ON_ACCENT,
          strokeWidth: Theme.ICON_STROKE_DEFAULT
        })
          .scale({ x: -1, y: 1 })
      } else {
        Icon({
          name: 'refresh',
          iconSize: Theme.ACTION_ICON,
          color: Theme.ON_ACCENT,
          strokeWidth: Theme.ICON_STROKE_DEFAULT
        })
      }
    }
    .width(36)
    .height(36)
    .padding(0)
    .backgroundColor(Theme.ACCENT)
    .enabled(!this.controller.isSyncRunning())
    .accessibilityText(this.controller.isSyncRunning()
      ? I18n.t('syncing')
      : (this.controller.isForceMode()
        ? I18n.t('cloud_sync_force_a11y') : I18n.t('cloud_sync_now')))
    .onClick(() => {
      if (this.controller.isForceMode()) {
        this.onForceUpload();
        return;
      }
      this.controller.syncManually().catch((err: BusinessError) => {
        noteFailure('SettingsSections', 'syncManually', err);
      });
    })
  }

  build() {
    Column() {
      GlassCard() {
        Row({ space: ACCOUNT_TEXT_GAP }) {
          this.Avatar()
          Text(this.accountTitle)
            .fontSize(Theme.F_LIST_TITLE)
            .fontColor(Theme.TEXT_1)
            .width('100%')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          if (this.accountBusy) {
            LoadingProgress()
              .width(Theme.SPINNER_SIZE_MEDIUM)
              .height(Theme.SPINNER_SIZE_MEDIUM)
              .color(Theme.ACCENT)
          }
        }
        .width('100%')
        .height(Theme.ROW_SINGLE)
        .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
        .accessibilityText(this.accountBusy
          ? `${this.accountTitle.length > 0 ? this.accountTitle : I18n.t('account_login')}` +
            `${I18n.t('clause_separator')}${I18n.t('syncing')}`
          : (this.accountTitle.length > 0 ? this.accountTitle : I18n.t('account_login')))
        .accessibilityDescription(this.loggedIn ? I18n.t('account_logout') : I18n.t('account_login'))
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityLevel('yes')
        .accessibilityGroup(true)
        .onClick(() => {
          this.onAccountTap();
        })

        if (this.loggedIn) {
          SettingsRow({
            glyphName: 'cloud-sync',
            title: $r('app.string.cloud_sync_enable'),
            trailing: SettingsRowTrailing.TOGGLE,
            toggleValue: this.appState.cloudSyncEnabled,
            toggleBusy: !this.appState.cloudSyncStateLoaded,
            toggleEnabled: !this.syncToggleBusy,
            toggleAccessibilityLabel: I18n.t('cloud_sync_enable'),
            guardToggleChanges: true,
            onToggle: (isOn: boolean) => {
              if (!this.appState.cloudSyncStateLoaded) {
                return;
              }
              this.controller.toggle(isOn).catch((err: BusinessError) => {
                noteFailure('SettingsSections', 'toggleCloudSync', err);
              });
            }
          })

          SettingsRow({
            glyphName: 'refresh',
            title: this.controller.syncRowTitle(),
            subtitle: this.controller.syncRowSubtitle(
              this.appState.cloudSyncProgressTable,
              this.appState.cloudSyncProgressDone,
              this.appState.cloudSyncProgressTotal),
            rowHeight: SettingsRowHeight.ROW_TWO_LINE,
            trailing: SettingsRowTrailing.ACTION,
            rowEnabled: this.appState.cloudSyncEnabled,
            trailingAction: (): void => {
              this.SyncAction()
            }
          })

          SettingsRow({
            glyphName: 'wifi-transfer',
            title: $r('app.string.cloud_audio_wifi_only'),
            trailing: SettingsRowTrailing.TOGGLE,
            rowEnabled: this.appState.cloudSyncEnabled,
            toggleValue: this.vm.audioWifiOnlyEnabled,
            toggleAccessibilityLabel: I18n.t('cloud_audio_wifi_only'),
            onToggle: (isOn: boolean) => {
              this.vm.cloudAudio.setAudioWifiOnlyEnabled(isOn);
            }
          })

          SettingsRow({
            glyphName: 'cloud-arrow-up',
            title: $r('app.string.cloud_audio_auto_upload_imported'),
            trailing: SettingsRowTrailing.TOGGLE,
            rowEnabled: this.appState.cloudSyncEnabled,
            toggleValue: this.vm.autoUploadImportedEnabled,
            toggleAccessibilityLabel: I18n.t('cloud_audio_auto_upload_imported'),
            onToggle: (isOn: boolean) => {
              this.vm.cloudAudio.setAutoUploadImportedEnabled(isOn);
            }
          })

          SettingsRow({
            glyphName: 'cloud',
            title: $r('app.string.cloud_audio_title'),
            subtitle: I18n.t('cloud_audio_usage', this.vm.cloudAudioCount,
              formatBytes(this.vm.cloudAudioBytes)),
            rowHeight: SettingsRowHeight.ROW_TWO_LINE,
            trailing: SettingsRowTrailing.CHEVRON,
            rowEnabled: true,
            accessibilityLabel: `${I18n.t('cloud_audio_title')}` +
              `${I18n.t('clause_separator')}` +
              `${I18n.t('cloud_audio_usage', this.vm.cloudAudioCount,
                formatBytes(this.vm.cloudAudioBytes))}`,
            onTap: () => {
              this.onOpenCloudAudio();
            }
          })
        }
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

/** 播放设置：音量自动增益与屏蔽名单。 */
@ComponentV2
export struct PlaybackSection {
  @Require @Param vm: PlayerViewModel;
  /** 双栏布局下作为右列首项时传 true，让“播放”标题与左列“同步”顶部对齐。 */
  @Param firstSection: boolean = false;
  @Event onOpenBlocked: () => void = () => {
  };
  private readonly loudnessItems: SegmentButtonV2Items = new SegmentButtonV2Items([
    { text: $r('app.string.volume_balance_off') },
    { text: $r('app.string.volume_balance_weak') },
    { text: $r('app.string.volume_balance_standard') },
    { text: $r('app.string.volume_balance_strong') }
  ]);

  @Local private blockedCountValue: number = 0;

  aboutToAppear(): void {
    this.blockedCountValue = this.vm.blocklist.blockedSongs().length;
  }

  @Monitor('vm.blockedIds', 'vm.libraryVersion')
  onBlockedChanged(): void {
    this.blockedCountValue = this.vm.blocklist.blockedSongs().length;
  }

  private blockedCount(): number {
    return this.blockedCountValue;
  }

  private loudnessIndex(): number {
    return loudnessModeIndex(this.vm.volumeBalance, this.vm.volumeBalanceTarget);
  }

  build() {
    Column() {
      SettingsSectionTitle({
        title: $r('app.string.playback_section'),
        topGap: this.firstSection ? 0 : SECTION_GAP
      })

      GlassCard() {
        SettingsRow({
          glyphSymbol: $r('sys.symbol.play_square'),
          title: $r('app.string.play_with_other_apps'),
          trailing: SettingsRowTrailing.TOGGLE,
          toggleValue: this.vm.playWithOtherApps,
          toggleAccessibilityLabel: I18n.t('play_with_other_apps'),
          onToggle: (isOn: boolean) => {
            this.vm.setPlayWithOtherApps(isOn);
          }
        })

        if (this.vm.desktopLyricSupported || this.vm.desktopLyricEnabled) {
          SettingsRow({
            glyphName: 'lyrics',
            title: $r('app.string.desktop_lyrics'),
            trailing: SettingsRowTrailing.TOGGLE,
            toggleValue: this.vm.desktopLyricEnabled,
            toggleAccessibilityLabel: I18n.t('desktop_lyrics'),
            onToggle: (isOn: boolean) => {
              this.vm.setDesktopLyricEnabled(isOn);
            }
          })
        }

        SettingsRow({
          glyphName: 'block',
          title: $r('app.string.blocked_songs'),
          trailing: SettingsRowTrailing.TEXT_CHEVRON,
          trailingText: this.blockedCount() > 0
            ? I18n.plural('song_count_short', this.blockedCount())
            : I18n.t('none_blocked'),
          accessibilityLabel: `${I18n.t('blocked_songs')}` +
            `${I18n.t('clause_separator')}` +
            `${this.blockedCount() > 0
              ? I18n.plural('song_count_short', this.blockedCount())
              : I18n.t('none_blocked')}`,
          onTap: () => {
            this.onOpenBlocked();
          }
        })

        Column() {
          Row() {
            SettingGlyph({ name: 'average_pace' })
            Text($r('app.string.volume_balance'))
              .fontSize(Theme.F_LIST_TITLE)
              .fontColor(Theme.TEXT_1)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .width('100%')
          .height(Theme.ROW_SINGLE)
          .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })

          Row() {
            TabSegmentButtonV2({
              items: this.loudnessItems,
              selectedIndex: this.loudnessIndex(),
              enableStateAnimation: true,
              $selectedIndex: (index: number) => {
                this.vm.setVolumeBalanceMode(index);
              }
            })
              .width('100%')
              .accessibilityText($r('app.string.volume_balance'))
          }
          .width('100%')
          .padding({
            left: Theme.PAGE_PADDING,
            right: Theme.PAGE_PADDING,
            bottom: Theme.PAGE_PADDING
          })
        }
        .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

/** 通知设置：跳转系统应用通知管理。 */
@ComponentV2
export struct NotificationSection {
  @Event onOpen: () => void = () => {
  };

  build() {
    Column() {
      SettingsSectionTitle({ title: $r('app.string.notification_section') })

      GlassCard() {
        SettingsRow({
          glyphSymbol: $r('sys.symbol.bell'),
          title: $r('app.string.notification_management'),
          trailing: SettingsRowTrailing.CHEVRON,
          accessibilityLabel: I18n.t('notification_management'),
          onTap: () => {
            this.onOpen();
          }
        })
      }

      Text($r('app.string.notification_management_hint'))
        .fontSize(Theme.F_AUX)
        .fontColor(Theme.TEXT_2)
        .width('100%')
        .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
        .margin({ top: 8 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

/** 交互设置：智感握姿（自动 / 固定左手 / 固定右手）。 */
@ComponentV2
export struct GripSection {
  private readonly itemsWithAuto: SegmentButtonV2Items = new SegmentButtonV2Items([
    { text: $r('app.string.grip_mode_auto') },
    { text: $r('app.string.grip_mode_left') },
    { text: $r('app.string.grip_mode_right') }
  ]);
  private readonly itemsManual: SegmentButtonV2Items = new SegmentButtonV2Items([
    { text: $r('app.string.grip_mode_left') },
    { text: $r('app.string.grip_mode_right') }
  ]);

  private currentItems(): SegmentButtonV2Items {
    return gripState.supported ? this.itemsWithAuto : this.itemsManual;
  }

  private selectedIndex(): number {
    return gripIndexFromMode(gripState.mode, gripState.supported);
  }

  private titleText(): Resource {
    return gripState.supported
      ? $r('app.string.grip_smart_title')
      : $r('app.string.grip_manual_title');
  }

  build() {
    Column() {
      SettingsSectionTitle({ title: $r('app.string.interaction_section') })

      GlassCard() {
        Column() {
          Row() {
            SettingGlyph({ symbol: $r('sys.symbol.phone_and_hand') })
            Text(this.titleText())
              .fontSize(Theme.F_LIST_TITLE)
              .fontColor(Theme.TEXT_1)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .width('100%')
          .height(Theme.ROW_SINGLE)
          .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })

          Row() {
            TabSegmentButtonV2({
              items: this.currentItems(),
              selectedIndex: this.selectedIndex(),
              enableStateAnimation: true,
              $selectedIndex: (index: number) => {
                gripState.setMode(gripModeFromIndex(index, gripState.supported));
              }
            })
              .width('100%')
              .accessibilityText(this.titleText())
          }
          .width('100%')
          .padding({
            left: Theme.PAGE_PADDING,
            right: Theme.PAGE_PADDING,
            bottom: Theme.PAGE_PADDING
          })
        }
        .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

/** 存储设置：音乐文件夹、NAS 与清除缓存入口。 */
@ComponentV2
export struct StorageSection {
  @Require @Param vm: PlayerViewModel;
  @Param cacheSize: number = 0;
  @Event onOpenFolders: () => void = () => {
  };
  @Event onOpenNas: () => void = () => {
  };
  @Event onClearCache: () => void = () => {
  };

  private folderSummary(): string {
    if (this.vm.folderSyncing) {
      if (this.vm.folderSyncScanned > 0) {
        return I18n.t('sync_song_progress', this.vm.folderSyncProcessed, this.vm.folderSyncScanned);
      }
      return I18n.t('syncing');
    }
    const folderCount: number = this.vm.folderUris.length;
    if (folderCount === 0) {
      return I18n.t('folder_not_selected');
    }
    return I18n.plural('folder_count', folderCount);
  }

  private nasSummary(): string {
    const count: number = this.vm.nasImporter.connections.length;
    return count > 0 ? I18n.plural('nas_connection_count', count) : I18n.t('nas_no_connection');
  }

  build() {
    Column() {
      SettingsSectionTitle({ title: $r('app.string.storage') })

      GlassCard() {
        SettingsRow({
          glyphName: 'folder',
          title: $r('app.string.music_folder'),
          trailing: SettingsRowTrailing.TEXT_CHEVRON,
          trailingLoading: this.vm.folderSyncing,
          trailingText: this.folderSummary(),
          accessibilityLabel: `${I18n.t('music_folder')}` +
            `${I18n.t('clause_separator')}${this.folderSummary()}`,
          onTap: () => {
            this.onOpenFolders();
          }
        })

        SettingsRow({
          glyphName: 'externaldrive-3',
          title: $r('app.string.nas_management'),
          trailing: SettingsRowTrailing.TEXT_CHEVRON,
          trailingText: this.nasSummary(),
          accessibilityLabel: `${I18n.t('nas_management')}` +
            `${I18n.t('clause_separator')}${this.nasSummary()}`,
          onTap: () => {
            this.onOpenNas();
          }
        })

        SettingsRow({
          glyphName: 'trash',
          title: $r('app.string.clear_cache'),
          trailing: SettingsRowTrailing.TEXT_CHEVRON,
          trailingText: formatBytes(this.cacheSize),
          accessibilityLabel: `${I18n.t('clear_cache')}` +
            `${I18n.t('clause_separator')}${formatBytes(this.cacheSize)}`,
          onTap: () => {
            this.onClearCache();
          }
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
