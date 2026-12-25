import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { LengthMetrics, SegmentButtonV2Items, SymbolGlyphModifier, TabSegmentButtonV2 } from '@kit.ArkUI';
import { I18n } from '../../common/I18n';
import { Theme } from '../../common/Theme';
import { noteFailure } from '../../common/BackgroundFailure';
import { showConfirmDialog } from '../../common/Dialog';
import { showAppToast } from '../../common/Toast';
import { TOAST_DEFAULT_MS } from '../../common/UiTiming';
import { Icon } from '../../common/Icons';
import { formatBytes } from '../../model/Song';
import { GlassCard } from '../../components/GlassCard';
import { PlayerViewModel } from '../../viewmodel/PlayerViewModel';
import { AppUiState } from '../../viewmodel/AppUiState';
import { SettingsCloudController } from './SettingsCloudController';
import { GripMode, gripIndexFromMode, gripModeFromIndex } from '../../common/GripMode';
import { GripState, gripState } from '../../viewmodel/GripState';
import { musicServerState } from '../../viewmodel/MusicServerState';
import { musicServerController } from '../../service/musicweb/MusicServerController';
import { SettingsRow, SettingsRowHeight, SettingsRowTrailing } from './SettingsRow';

const SECTION_GAP: number = 24;
const SECTION_BOTTOM_GAP: number = 8;
const ACCOUNT_AVATAR_SIZE: number = 40;
const ACCOUNT_TEXT_GAP: number = 12;
const CALIBRATION_PROGRESS_HEIGHT: number = 3;
const CALIBRATION_ACTION_SIZE: number = 36;
const CALIBRATION_ACTION_ICON_SIZE: number = 18;
const CALIBRATION_SPIN_FRAME_MS: number = 30;
const CALIBRATION_SPIN_STEP_DEG: number = 12;

/** 英文分段标签更长，降 1fp 避免 4 等分项内被挤压。 */
function segmentFontSize(): LengthMetrics {
  return LengthMetrics.fp(I18n.isEnglish() ? 13 : 14);
}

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
      this.controller.handleManualSyncTap().catch((err: BusinessError) => {
        noteFailure('SettingsSections', 'handleManualSyncTap', err);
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
              this.controller.setCloudSyncEnabled(isOn).catch((err: BusinessError) => {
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

/** 低功耗模式（音乐服务器）行：开关绑定本地镜像，开启前二次确认；取消或关闭弹窗时开关回弹。 */
@ComponentV2
struct LowPowerModeRow {
  @Param lowPower: boolean = false;
  @Local private switchOn: boolean = false;

  aboutToAppear(): void {
    this.switchOn = this.lowPower;
  }

  @Monitor('lowPower')
  private onLowPowerChanged(): void {
    this.switchOn = this.lowPower;
  }

  private onToggle(isOn: boolean): void {
    if (!isOn) {
      this.switchOn = false;
      musicServerController.setLowPower(false);
      return;
    }
    // 先与 Toggle 视觉一致；取消/关闭弹窗时置回 false 触发属性变化把开关拨回
    this.switchOn = true;
    showConfirmDialog(this.getUIContext(), {
      title: $r('app.string.low_power_mode_title'),
      message: $r('app.string.low_power_confirm_message'),
      confirmLabel: I18n.t('low_power_confirm_action'),
      cancelLabel: I18n.t('cancel'),
      onConfirm: () => {
        musicServerController.setLowPower(true);
      },
      onCancel: () => {
        this.switchOn = false;
      },
      onWillDismiss: (action: DismissDialogAction) => {
        action.dismiss();
        this.switchOn = false;
      }
    });
  }

  build() {
    SettingsRow({
      glyphName: 'low-power',
      title: $r('app.string.low_power_mode_title'),
      trailing: SettingsRowTrailing.TOGGLE,
      toggleValue: this.switchOn,
      toggleAccessibilityLabel: I18n.t('low_power_mode_title'),
      onToggle: (isOn: boolean) => {
        this.onToggle(isOn);
      }
    })
  }
}

/** 播放设置：音量平衡、屏蔽名单、音乐服务器与低功耗模式。 */
@ComponentV2
export struct PlaybackSection {
  @Require @Param vm: PlayerViewModel;
  @Event onOpenBlocklist: () => void = () => {
  };
  @Local private blocklistCountValue: number = 0;
  @Local private uncalibratedCountValue: number = 0;
  @Local private calibrationIconAngle: number = 0;
  private calibrationIconTimer: number = -1;

  aboutToAppear(): void {
    this.blocklistCountValue = this.vm.blocklist.blocklistSongs().length;
    this.uncalibratedCountValue = this.vm.pendingLoudnessCalibrationCount();
    if (this.vm.loudnessCalibrationRunning) {
      this.startCalibrationSpin();
    }
    musicServerController.refreshAvailability();
  }

  aboutToDisappear(): void {
    this.stopCalibrationSpin();
  }

  @Monitor('vm.blocklistIds', 'vm.libraryVersion', 'vm.volumeBalance',
    'vm.loudnessCalibrationRunning', 'vm.loudnessCalibrationProcessed')
  onPlaybackSectionChanged(): void {
    this.blocklistCountValue = this.vm.blocklist.blocklistSongs().length;
    this.uncalibratedCountValue = this.vm.pendingLoudnessCalibrationCount();
  }

  @Monitor('vm.loudnessCalibrationRunning')
  onCalibrationRunningChanged(): void {
    if (this.vm.loudnessCalibrationRunning) {
      this.startCalibrationSpin();
    } else {
      this.stopCalibrationSpin();
    }
  }

  private startCalibrationSpin(): void {
    this.stopCalibrationSpin();
    this.calibrationIconAngle = 0;
    this.scheduleCalibrationSpin();
  }

  private scheduleCalibrationSpin(): void {
    this.calibrationIconTimer = setTimeout(() => {
      this.calibrationIconTimer = -1;
      if (!this.vm.loudnessCalibrationRunning) {
        this.calibrationIconAngle = 0;
        return;
      }
      this.calibrationIconAngle = (this.calibrationIconAngle + CALIBRATION_SPIN_STEP_DEG) % 360;
      this.scheduleCalibrationSpin();
    }, CALIBRATION_SPIN_FRAME_MS);
  }

  private stopCalibrationSpin(): void {
    if (this.calibrationIconTimer >= 0) {
      clearTimeout(this.calibrationIconTimer);
      this.calibrationIconTimer = -1;
    }
    this.calibrationIconAngle = 0;
  }

  private blocklistCount(): number {
    return this.blocklistCountValue;
  }

  private showCalibrationRow(): boolean {
    return this.vm.volumeBalance &&
      (this.vm.loudnessCalibrationRunning || this.uncalibratedCountValue > 0);
  }

  private calibrationSubtitle(): string {
    if (this.vm.loudnessCalibrationRunning) {
      return I18n.t('loudness_calibrate_progress',
        this.vm.loudnessCalibrationProcessed, this.vm.loudnessCalibrationTotal);
    }
    return I18n.t('loudness_calibrate_pending', this.uncalibratedCountValue);
  }

  private calibrationProgress(): number {
    const total: number = this.vm.loudnessCalibrationTotal;
    if (total <= 0) {
      return 0;
    }
    return Math.max(0, Math.min(1, this.vm.loudnessCalibrationProcessed / total));
  }

  private musicServerSubtitle(): string {
    if (musicServerState.busy) {
      return I18n.t('music_server_starting');
    }
    if (!musicServerState.running) {
      return '';
    }
    if (musicServerState.pin.length === 0) {
      return musicServerState.address;
    }
    return `${musicServerState.address}\n${I18n.t('music_server_pin_line', musicServerState.pin)}`;
  }

  private serverAddressClickable(): boolean {
    return !musicServerState.busy && musicServerState.running && musicServerState.address.length > 0;
  }

  private openServerAddress(): void {
    const address: string = musicServerState.address;
    if (address.length === 0) {
      return;
    }
    const context: common.UIAbilityContext | undefined =
      this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (context === undefined) {
      return;
    }
    context.openLink(address).catch((err: BusinessError) => {
      noteFailure('PlaybackSection', 'openServerAddress', err);
      showAppToast(this.getUIContext(), I18n.t('music_server_open_failed'), TOAST_DEFAULT_MS);
    });
  }

  @Builder
  CalibrationRow() {
    Stack({ alignContent: Alignment.Bottom }) {
      SettingsRow({
        glyphSymbol: $r('sys.symbol.scanninglocal'),
        title: $r('app.string.loudness_calibrate_title'),
        subtitle: this.calibrationSubtitle(),
        rowHeight: SettingsRowHeight.ROW_TWO_LINE,
        trailing: SettingsRowTrailing.ACTION,
        trailingAction: (): void => {
          this.CalibrateAction()
        }
      })
      if (this.vm.loudnessCalibrationRunning) {
        Progress({
          value: this.calibrationProgress(),
          total: 1,
          type: ProgressType.Linear
        })
          .width('100%')
          .height(CALIBRATION_PROGRESS_HEIGHT)
          .color(Theme.ACCENT)
          .backgroundColor(Theme.TRACK_UNPLAYED)
          .style({ strokeWidth: CALIBRATION_PROGRESS_HEIGHT, enableSmoothEffect: true })
          .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
  }

  @Builder
  CalibrateAction() {
    Button({ type: ButtonType.Circle, stateEffect: true }) {
      SymbolGlyph($r('sys.symbol.arrow_2_circlepath'))
        .fontSize(`${CALIBRATION_ACTION_ICON_SIZE}vp`)
        .fontWeight(FontWeight.Regular)
        .fontColor([Theme.ON_ACCENT])
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        .width(CALIBRATION_ACTION_ICON_SIZE)
        .height(CALIBRATION_ACTION_ICON_SIZE)
        .rotate({ angle: this.calibrationIconAngle })
    }
    .width(CALIBRATION_ACTION_SIZE)
    .height(CALIBRATION_ACTION_SIZE)
    .padding(0)
    .backgroundColor(Theme.ACCENT)
    .enabled(!this.vm.loudnessCalibrationRunning)
    .accessibilityText(this.vm.loudnessCalibrationRunning
      ? I18n.t('loudness_calibrate_progress',
        this.vm.loudnessCalibrationProcessed, this.vm.loudnessCalibrationTotal)
      : I18n.t('loudness_calibrate_action'))
    .onClick(() => {
      if (!this.vm.loudnessCalibrationRunning) {
        this.vm.calibrateUncalibratedLoudness();
      }
    })
  }

  build() {
    Column() {
      SettingsSectionTitle({
        title: $r('app.string.playback_section'),
        topGap: SECTION_GAP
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
          trailingText: this.blocklistCount() > 0
            ? I18n.plural('song_count_short', this.blocklistCount())
            : I18n.t('none_blocked'),
          accessibilityLabel: `${I18n.t('blocked_songs')}` +
            `${I18n.t('clause_separator')}` +
            `${this.blocklistCount() > 0
              ? I18n.plural('song_count_short', this.blocklistCount())
              : I18n.t('none_blocked')}`,
          onTap: () => {
            this.onOpenBlocklist();
          }
        })

        SettingsRow({
          glyphName: 'average_pace',
          title: $r('app.string.volume_balance'),
          trailing: SettingsRowTrailing.TOGGLE,
          toggleValue: this.vm.volumeBalance,
          toggleAccessibilityLabel: I18n.t('volume_balance'),
          onToggle: (isOn: boolean) => {
            this.vm.setVolumeBalance(isOn);
          }
        })

        if (this.showCalibrationRow()) {
          this.CalibrationRow()
        }

        if (musicServerState.available) {
          SettingsRow({
            glyphName: 'music-server',
            title: $r('app.string.music_server_title'),
            subtitle: this.musicServerSubtitle(),
            subtitleClickable: this.serverAddressClickable(),
            onSubtitleTap: () => {
              this.openServerAddress();
            },
            rowHeight: (musicServerState.busy || musicServerState.running)
              ? SettingsRowHeight.ROW_TWO_LINE : SettingsRowHeight.ROW_SINGLE,
            trailing: SettingsRowTrailing.TOGGLE,
            toggleValue: musicServerState.enabled,
            toggleBusy: musicServerState.busy,
            toggleEnabled: !musicServerState.busy,
            toggleAccessibilityLabel: I18n.t('music_server_title'),
            onToggle: (isOn: boolean) => {
              musicServerController.setEnabled(isOn);
            }
          })

          if (musicServerState.enabled) {
            LowPowerModeRow({ lowPower: musicServerState.lowPower })
          }
        }
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

/** 通知设置：跳转系统应用通知管理。 */
@ComponentV2
export struct NotificationSection {
  /** 双栏布局下作为某列首项时传 true，让分组标题与另一列首项顶部对齐。 */
  @Param firstSection: boolean = false;
  @Event onOpen: () => void = () => {
  };

  build() {
    Column() {
      SettingsSectionTitle({
        title: $r('app.string.notification_section'),
        topGap: this.firstSection ? 0 : SECTION_GAP
      })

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

/** 交互设置：曲库布局（列表 / 网格）与智感握姿（自动 / 固定左手 / 固定右手）。 */
@ComponentV2
export struct InteractionSection {
  /** 双栏布局下作为某列首项时传 true，让分组标题与另一列首项顶部对齐。 */
  @Param firstSection: boolean = false;
  @Param listRowsLayout: boolean = true;
  @Event onSelectLayout: (listRows: boolean) => void = () => {
  };
  @Local private grip: GripState = gripState;
  @Local private gripGlyphTransitionKey: number = 0;
  private readonly rightHandSymbolModifier: SymbolGlyphModifier = this.buildRightHandSymbolModifier();
  private readonly layoutItems: SegmentButtonV2Items = new SegmentButtonV2Items([
    { text: $r('app.string.library_layout_list'), symbol: $r('sys.symbol.square_text_grid_1x2') },
    { text: $r('app.string.library_layout_grid'), symbol: $r('sys.symbol.grid') }
  ]);
  private readonly itemsWithAuto: SegmentButtonV2Items = new SegmentButtonV2Items([
    { text: $r('app.string.grip_mode_auto'), symbol: $r('sys.symbol.character_arrow_2_circlepath') },
    { text: $r('app.string.grip_mode_left'), symbol: $r('sys.symbol.phone_and_hand') },
    {
      text: $r('app.string.grip_mode_right'),
      symbol: $r('sys.symbol.phone_and_hand'),
      symbolModifier: this.rightHandSymbolModifier
    }
  ]);
  private readonly itemsManual: SegmentButtonV2Items = new SegmentButtonV2Items([
    { text: $r('app.string.grip_mode_left'), symbol: $r('sys.symbol.phone_and_hand') },
    {
      text: $r('app.string.grip_mode_right'),
      symbol: $r('sys.symbol.phone_and_hand'),
      symbolModifier: this.rightHandSymbolModifier
    }
  ]);

  private buildRightHandSymbolModifier(): SymbolGlyphModifier {
    const modifier: SymbolGlyphModifier = new SymbolGlyphModifier($r('sys.symbol.phone_and_hand'));
    modifier.scale({ x: -1, y: 1 });
    return modifier;
  }

  private titleText(): Resource {
    return gripState.supported
      ? $r('app.string.grip_smart_title')
      : $r('app.string.grip_manual_title');
  }

  /** 不支持自动时，档位 UI 将非左手值统一落到右手；图标按同样规则取有效档位。 */
  private gripIconMode(): GripMode {
    if (gripState.supported) {
      return gripState.mode;
    }
    return gripState.mode === GripMode.LEFT ? GripMode.LEFT : GripMode.RIGHT;
  }

  private gripGlyphSymbol(): Resource {
    return this.gripIconMode() === GripMode.AUTO
      ? $r('sys.symbol.character_arrow_2_circlepath')
      : $r('sys.symbol.phone_and_hand');
  }

  private gripGlyphFlipX(): boolean {
    return this.gripIconMode() === GripMode.RIGHT;
  }

  private currentItems(): SegmentButtonV2Items {
    return gripState.supported ? this.itemsWithAuto : this.itemsManual;
  }

  private selectedIndex(): number {
    return gripIndexFromMode(gripState.mode, gripState.supported);
  }

  @Monitor('grip.supported')
  private onGripSupportedChanged(): void {
    this.gripGlyphTransitionKey++;
  }

  build() {
    Column() {
      SettingsSectionTitle({
        title: $r('app.string.interaction_section'),
        topGap: this.firstSection ? 0 : SECTION_GAP
      })

      GlassCard() {
        Column() {
          SettingsRow({
            glyphSymbol: this.listRowsLayout
              ? $r('sys.symbol.square_text_grid_1x2')
              : $r('sys.symbol.grid'),
            title: $r('app.string.library_layout_title')
          })

          Row() {
            TabSegmentButtonV2({
              items: this.layoutItems,
              selectedIndex: this.listRowsLayout ? 0 : 1,
              itemFontSize: segmentFontSize(),
              itemSelectedFontSize: segmentFontSize(),
              enableStateAnimation: true,
              $selectedIndex: (index: number) => {
                this.onSelectLayout(index === 0);
              }
            })
              .width('100%')
              .accessibilityText($r('app.string.library_layout_title'))
          }
          .width('100%')
          .padding({
            left: Theme.PAGE_PADDING,
            right: Theme.PAGE_PADDING,
            bottom: Theme.PAGE_PADDING
          })
        }
        .width('100%')

        Column() {
          SettingsRow({
            glyphSymbol: this.gripGlyphSymbol(),
            glyphFlipX: this.gripGlyphFlipX(),
            glyphTransitionKey: this.gripGlyphTransitionKey,
            title: this.titleText()
          })

          Row() {
            TabSegmentButtonV2({
              items: this.currentItems(),
              selectedIndex: this.selectedIndex(),
              itemFontSize: segmentFontSize(),
              itemSelectedFontSize: segmentFontSize(),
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
    if (this.vm.musicFolderSyncing) {
      if (this.vm.musicFolderSyncScanned > 0) {
        return I18n.t('sync_song_progress', this.vm.musicFolderSyncProcessed, this.vm.musicFolderSyncScanned);
      }
      return I18n.t('syncing');
    }
    const folderCount: number = this.vm.musicFolderUris.length;
    if (folderCount === 0) {
      return I18n.t('folder_not_selected');
    }
    return I18n.plural('folder_count', folderCount);
  }

  private nasSummary(): string {
    const count: number = this.vm.nasTabController.connections.length;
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
          trailingLoading: this.vm.musicFolderSyncing,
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
