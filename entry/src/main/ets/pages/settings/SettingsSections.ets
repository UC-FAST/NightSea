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

const SECTION_GAP: number = 24;
const SECTION_BOTTOM_GAP: number = 8;
const ICON_GAP: number = 6;
const ACTION_GAP: number = 12;
const ACCOUNT_AVATAR_SIZE: number = 40;
const ACCOUNT_TEXT_GAP: number = 12;
const TOGGLE_TOUCH_GUARD_MS: number = 1500;

/** 设置页分组标题。 */
@ComponentV2
export struct SettingsSectionTitle {
  @Param title: ResourceStr = '';

  build() {
    Text(this.title)
      .fontSize(Theme.F_GROUP_TITLE)
      .fontWeight(FontWeight.Bold)
      .fontColor(Theme.TEXT_3)
      .width('100%')
      .margin({ top: SECTION_GAP, bottom: SECTION_BOTTOM_GAP })
  }
}

/** 设置行左侧图标。 */
@ComponentV2
export struct SettingGlyph {
  @Param name: string = '';
  @Param symbol: Resource | undefined = undefined;

  build() {
    if (this.symbol !== undefined) {
      SymbolGlyph(this.symbol)
        .fontSize(24)
        .fontColor([Theme.TEXT_2])
        .margin({ right: ACTION_GAP })
        .accessibilityLevel('no')
    } else {
      Icon({ name: this.name, iconSize: Theme.ICON_SIZE_DEFAULT, color: Theme.TEXT_2, strokeWidth: Theme.ICON_STROKE_THIN })
        .margin({ right: ACTION_GAP })
        .accessibilityLevel('no')
    }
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
  @Local private toggleTouchedAt: number = 0;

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
          Row() {
            SettingGlyph({ name: 'cloud-sync' })
          Text($r('app.string.cloud_sync_enable'))
            .fontSize(Theme.F_LIST_TITLE)
            .fontColor(Theme.TEXT_1)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          if (this.appState.cloudSyncStateLoaded) {
            Toggle({ type: ToggleType.Switch, isOn: this.appState.cloudSyncEnabled })
              .selectedColor(Theme.ACCENT)
              .accessibilityText($r('app.string.cloud_sync_enable'))
              .enabled(!this.syncToggleBusy)
              .onTouch((event: TouchEvent) => {
                if (event.type === TouchType.Down) {
                  this.toggleTouchedAt = Date.now();
                }
              })
              .onChange((isOn: boolean) => {
                if (!this.appState.cloudSyncStateLoaded) {
                  return;
                }
                // 忽略状态回写/页面重建产生的程序化 onChange，只接受真实触摸。
                if (Date.now() - this.toggleTouchedAt > TOGGLE_TOUCH_GUARD_MS) {
                  return;
                }
                this.controller.toggle(isOn).catch((err: BusinessError) => {
                  noteFailure('SettingsSections', 'toggleCloudSync', err);
                });
              })
          } else {
            LoadingProgress()
              .width(Theme.SPINNER_SIZE_MEDIUM)
              .height(Theme.SPINNER_SIZE_MEDIUM)
              .color(Theme.ACCENT)
              .accessibilityText(I18n.t('syncing'))
          }
        }
        .width('100%')
        .height(Theme.ROW_SINGLE)
        .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })

        Row() {
          SettingGlyph({ name: 'refresh' })
          Column({ space: 2 }) {
            Text(this.controller.syncRowTitle())
              .fontSize(Theme.F_LIST_TITLE)
              .fontColor(Theme.TEXT_1)
              .width('100%')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.controller.syncRowSubtitle(
              this.appState.cloudSyncProgressTable,
              this.appState.cloudSyncProgressDone,
              this.appState.cloudSyncProgressTotal))
              .fontSize(Theme.F_AUX)
              .fontColor(Theme.TEXT_3)
              .width('100%')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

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
          .enabled(this.appState.cloudSyncEnabled && !this.controller.isSyncRunning())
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
        .width('100%')
        .height(Theme.ROW_TWO_LINE)
        .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
        .opacity(this.appState.cloudSyncEnabled ? 1 : 0.45)

        Row() {
          SettingGlyph({ name: 'wifi-transfer' })
          Text($r('app.string.cloud_audio_wifi_only'))
            .fontSize(Theme.F_LIST_TITLE)
            .fontColor(Theme.TEXT_1)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          Toggle({ type: ToggleType.Switch, isOn: this.vm.audioWifiOnlyEnabled })
            .selectedColor(Theme.ACCENT)
            .accessibilityText($r('app.string.cloud_audio_wifi_only'))
            .enabled(this.appState.cloudSyncEnabled)
            .onChange((isOn: boolean) => {
              this.vm.cloudAudio.setAudioWifiOnlyEnabled(isOn);
            })
        }
        .width('100%')
        .height(Theme.ROW_SINGLE)
        .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
        .enabled(this.appState.cloudSyncEnabled)
        .opacity(this.appState.cloudSyncEnabled ? 1 : 0.45)

        Row() {
          SettingGlyph({ name: 'cloud-arrow-up' })
          Text($r('app.string.cloud_audio_auto_upload_imported'))
            .fontSize(Theme.F_LIST_TITLE)
            .fontColor(Theme.TEXT_1)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          Toggle({ type: ToggleType.Switch, isOn: this.vm.autoUploadImportedEnabled })
            .selectedColor(Theme.ACCENT)
            .accessibilityText($r('app.string.cloud_audio_auto_upload_imported'))
            .enabled(this.appState.cloudSyncEnabled)
            .onChange((isOn: boolean) => {
              this.vm.cloudAudio.setAutoUploadImportedEnabled(isOn);
            })
        }
        .width('100%')
        .height(Theme.ROW_SINGLE)
        .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
        .enabled(this.appState.cloudSyncEnabled)
        .opacity(this.appState.cloudSyncEnabled ? 1 : 0.45)

        Row() {
          SettingGlyph({ name: 'cloud' })
          Column({ space: 2 }) {
            Text($r('app.string.cloud_audio_title'))
              .fontSize(Theme.F_LIST_TITLE)
              .fontColor(Theme.TEXT_1)
              .width('100%')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(I18n.t('cloud_audio_usage', this.vm.cloudAudioCount,
              formatBytes(this.vm.cloudAudioBytes)))
              .fontSize(Theme.F_AUX)
              .fontColor(Theme.TEXT_3)
              .width('100%')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Icon({ name: 'chevron-right', iconSize: Theme.ICON_SIZE_SMALL, color: Theme.TEXT_3, strokeWidth: Theme.ICON_STROKE_DEFAULT })
        }
        .width('100%')
        .height(Theme.ROW_TWO_LINE)
        .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
        .accessibilityText(`${I18n.t('cloud_audio_title')}` +
          `${I18n.t('clause_separator')}` +
          `${I18n.t('cloud_audio_usage', this.vm.cloudAudioCount,
            formatBytes(this.vm.cloudAudioBytes))}`)
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityLevel('yes')
        .accessibilityGroup(true)
        .onClick(() => {
          this.onOpenCloudAudio();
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
  @Event onOpenBlocked: () => void = () => {
  };
  private readonly loudnessItems: SegmentButtonV2Items = new SegmentButtonV2Items([
    { text: $r('app.string.volume_balance_off') },
    { text: $r('app.string.volume_balance_weak') },
    { text: $r('app.string.volume_balance_standard') },
    { text: $r('app.string.volume_balance_strong') }
  ]);

  private blockedCount(): number {
    return this.vm.blocklist.blockedSongs().length;
  }

  private loudnessIndex(): number {
    return loudnessModeIndex(this.vm.volumeBalance, this.vm.volumeBalanceTarget);
  }

  build() {
    Column() {
      SettingsSectionTitle({ title: $r('app.string.playback_section') })

      GlassCard() {
        Row() {
          SettingGlyph({ symbol: $r('sys.symbol.play_square') })
          Text($r('app.string.play_with_other_apps'))
            .fontSize(Theme.F_LIST_TITLE)
            .fontColor(Theme.TEXT_1)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          Toggle({ type: ToggleType.Switch, isOn: this.vm.playWithOtherApps })
            .selectedColor(Theme.ACCENT)
            .accessibilityText($r('app.string.play_with_other_apps'))
            .onChange((isOn: boolean) => {
              this.vm.setPlayWithOtherApps(isOn);
            })
        }
        .width('100%')
        .height(Theme.ROW_SINGLE)
        .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })

        if (this.vm.desktopLyricSupported || this.vm.desktopLyricEnabled) {
          Row() {
            SettingGlyph({ name: 'lyrics' })
            Text($r('app.string.desktop_lyrics'))
              .fontSize(Theme.F_LIST_TITLE)
              .fontColor(Theme.TEXT_1)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            Toggle({ type: ToggleType.Switch, isOn: this.vm.desktopLyricEnabled })
              .selectedColor(Theme.ACCENT)
              .accessibilityText($r('app.string.desktop_lyrics'))
              .onChange((isOn: boolean) => {
                this.vm.setDesktopLyricEnabled(isOn);
              })
          }
          .width('100%')
          .height(Theme.ROW_SINGLE)
          .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
        }

        Row() {
          SettingGlyph({ name: 'block' })
          Text($r('app.string.blocked_songs'))
            .fontSize(Theme.F_LIST_TITLE)
            .fontColor(Theme.TEXT_1)
          Blank()
          Text(this.blockedCount() > 0
            ? I18n.plural('song_count_short', this.blockedCount())
            : I18n.t('none_blocked'))
            .fontSize(Theme.F_SECONDARY)
            .fontColor(Theme.TEXT_2)
            .margin({ right: ICON_GAP })
          Icon({ name: 'chevron-right', iconSize: 20, color: Theme.TEXT_3 })
        }
        .width('100%')
        .height(Theme.ROW_SINGLE)
        .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
        .accessibilityText(`${I18n.t('blocked_songs')}` +
          `${I18n.t('clause_separator')}` +
          `${this.blockedCount() > 0
            ? I18n.plural('song_count_short', this.blockedCount())
            : I18n.t('none_blocked')}`)
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityLevel('yes')
        .accessibilityGroup(true)
        .onClick(() => {
          this.onOpenBlocked();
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
        Row() {
          SettingGlyph({ symbol: $r('sys.symbol.bell') })
          Text($r('app.string.notification_management'))
            .fontSize(Theme.F_LIST_TITLE)
            .fontColor(Theme.TEXT_1)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          Icon({ name: 'chevron-right', iconSize: 20, color: Theme.TEXT_3 })
        }
        .width('100%')
        .height(Theme.ROW_SINGLE)
        .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
        .accessibilityText(I18n.t('notification_management'))
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityLevel('yes')
        .accessibilityGroup(true)
        .onClick(() => {
          this.onOpen();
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

  build() {
    Column() {
      SettingsSectionTitle({ title: $r('app.string.interaction_section') })

      GlassCard() {
        Column() {
          Row() {
            SettingGlyph({ symbol: $r('sys.symbol.phone_and_hand') })
            Text($r('app.string.grip_smart_title'))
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
              .accessibilityText($r('app.string.grip_smart_title'))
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

/** 存储设置：音乐文件夹与清除缓存入口。 */
@ComponentV2
export struct StorageSection {
  @Require @Param vm: PlayerViewModel;
  @Param cacheSize: number = 0;
  @Event onOpenFolders: () => void = () => {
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

  build() {
    Column() {
      SettingsSectionTitle({ title: $r('app.string.storage') })

      GlassCard() {
        Row() {
          SettingGlyph({ name: 'folder' })
          Text($r('app.string.music_folder'))
            .fontSize(Theme.F_LIST_TITLE)
            .fontColor(Theme.TEXT_1)
          Blank()
          if (this.vm.folderSyncing) {
            LoadingProgress()
              .width(16)
              .height(16)
              .color(Theme.ACCENT)
              .margin({ right: 6 })
          }
          Text(this.folderSummary())
            .fontSize(Theme.F_SECONDARY)
            .fontColor(Theme.TEXT_2)
            .margin({ right: ICON_GAP })
          Icon({ name: 'chevron-right', iconSize: 20, color: Theme.TEXT_3 })
        }
        .width('100%')
        .height(Theme.ROW_SINGLE)
        .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
        .accessibilityText(`${I18n.t('music_folder')}` +
          `${I18n.t('clause_separator')}${this.folderSummary()}`)
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityLevel('yes')
        .accessibilityGroup(true)
        .onClick(() => {
          this.onOpenFolders();
        })

        Row() {
          SettingGlyph({ name: 'trash' })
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
        .accessibilityText(`${I18n.t('clear_cache')}` +
          `${I18n.t('clause_separator')}${formatBytes(this.cacheSize)}`)
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityLevel('yes')
        .accessibilityGroup(true)
        .onClick(() => {
          this.onClearCache();
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
