import { common } from '@kit.AbilityKit';
import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { advanceMigrationTapCount, MigrationTapResult } from '../common/MigrationStatusRules';
import {
  collectDeviceMigrationStatus, DeviceMigrationStatus, formatDeviceMigrationStatus
} from '../service/MigrationStatusService';
import { NasConnection } from '../model/NasConnection';
import { Icon } from '../common/Icons';
import { copyPlainText } from '../common/Clipboard';
import { songCopyText } from '../common/SongCopyText';
import { showAppToast } from '../common/Toast';
import { formatBytes, formatDuration } from '../model/Song';
import { COVER_SPIN_FRAME_MS } from '../common/UiTiming';
import { SHEET_CONTENT_PADDING, SHEET_HEADER_BOTTOM_GAP, SHEET_SECTION_GAP } from '../common/LayoutConstants';
import {
  SongInfoCoverView, SongInfoLyricsView, SongInfoPresenter, SongInfoViewData
} from '../viewmodel/SongInfoPresenter';
import { SheetHeader } from './SheetHeader';
import { SongInfoRow } from './SongInfoRow';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';
import { Song } from '../model/Song';
import { LOUDNESS_TARGET_STANDARD } from '../model/LoudnessTarget';
import { appliedGain, isCalibratedSource } from '../service/audio/AudioLoudnessMath';
import { dlnaDisplayFileName, dlnaDisplayRemotePath } from '../service/dlna/DlnaPathRules';

const INFO_LABEL_WIDTH_ZH: number = 76;
const INFO_LABEL_WIDTH_EN: number = 104;
const INFO_ROW_PADDING: number = 7;
const INFO_STACK_GAP: number = 4;
const INFO_SUBTITLE_GAP: number = 2;
const COVER_RETRY_VISUAL_SIZE: number = 24;
const COVER_RETRY_HIT_SIZE: number = 36;
const COVER_RETRY_ICON_SIZE: number = 14;
const COVER_RETRY_TEXT_GAP: number = 6;
const COPY_BUTTON_GAP: number = 8;
const COPY_BUTTON_VISUAL_SIZE: number = 36;
const COPY_BUTTON_HIT_SIZE: number = 44;
const COPY_ICON_SIZE: number = 18;
const COPY_ICON_SWITCH_MS: number = 180;
const COPY_ICON_SWITCH_SCALE: number = 0.72;


/** 歌曲信息窗口：文件和音频技术信息在组件内部异步读取，避免外层 Sheet 不随状态刷新。 */
@ComponentV2
export struct SongInfoSheet {
  @Require @Param vm: PlayerViewModel;
  @Param songId: string = '';
  @Param title: string = '';
  @Param artist: string = '';
  @Param album: string = '';
  @Param filePath: string = '';
  @Param sourcePath: string = '';
  @Param coverPath: string = '';
  @Param initialDurationMs: number = 0;
  @Param initialFileSize: number = 0;
  @Param playCount: number = 0;
  @Param cloudOnly: boolean = false;
  /** NAS 在线歌曲：只展示远端文件信息，不读取本地技术信息。 */
  @Param remoteOnly: boolean = false;
  @Param dlnaConnection: boolean = false;
  @Param nasConnectionName: string = '';
  @Param loudnessGainDb: number = 0;
  @Param loudnessPeak: number = 0;
  @Param loudnessReady: boolean = false;
  @Param loudnessSource: string = '';
  @Param showBack: boolean = false;
  @Event onClose: () => void = () => {
  };
  @Event onBack: () => void = () => {
  };
  /** “暂无封面”右侧的刷新按钮：手动重试在线封面。 */
  @Event onRefreshCover: () => Promise<boolean> = () => Promise.resolve(false);
  @Local private durationMs: number = 0;
  @Local private fileSize: number = 0;
  @Local private sampleRateLabel: string = '';
  @Local private channelsLabel: string = '';
  @Local private bitDepthLabel: string = '';
  @Local private mimeType: string = '';
  @Local private lyricsSourceLabel: string = '';
  @Local private lyricsPath: string = '';
  @Local private coverSourceLabel: string = '';
  @Local private coverMissing: boolean = false;
  @Local private coverRefreshing: boolean = false;
  @Local private coverSpin: number = 0;
  @Local private copied: boolean = false;
  private coverSpinTimer: number = -1;
  private coverRefreshToken: number = 0;
  private copyRequestToken: number = 0;
  private loadToken: number = 0;
  private lastSongId: string = '';
  private presenter: SongInfoPresenter = new SongInfoPresenter();
  private migrationTapCount: number = 0;
  private migrationTapAt: number = 0;
  private migrationStatusLoading: boolean = false;

  aboutToAppear(): void {
    this.lastSongId = this.songId;
    this.resetAndLoad();
  }

  aboutToDisappear(): void {
    this.loadToken++;
    this.coverRefreshToken++;
    this.copyRequestToken++;
    this.resetMigrationTaps();
    this.stopCoverSpin();
  }

  @Monitor('songId')
  onSongChanged(mon?: IMonitor): void {
    if (this.songId === this.lastSongId) {
      return;
    }
    this.lastSongId = this.songId;
    this.resetCopyState();
    this.resetMigrationTaps();
    this.resetAndLoad();
  }

  @Monitor('title', 'artist')
  onCopySourceChanged(mon?: IMonitor): void {
    this.resetCopyState();
  }

  @Monitor('vm.lyricsSourceSignature')
  onLyricsSourceSignatureChanged(mon?: IMonitor): void {
    this.loadLyricsSource();
  }

  @Monitor('vm.coverVersion')
  onCoverVersionChanged(mon?: IMonitor): void {
    this.loadCoverSource();
  }

  @Monitor('vm.libraryVersion')
  onLibraryVersionChanged(mon?: IMonitor): void {
    this.resetAndLoad();
  }

  private resetAndLoad(): void {
    this.durationMs = this.initialDurationMs;
    this.fileSize = this.initialFileSize;
    this.sampleRateLabel = I18n.t('unknown');
    this.channelsLabel = I18n.t('unknown');
    this.bitDepthLabel = I18n.t('unknown');
    this.mimeType = '';
    this.coverSourceLabel = '';
    this.coverMissing = false;
    if (this.remoteOnly) {
      this.loadToken++;
      return;
    }
    this.loadLyricsSource();
    this.loadCoverSource();
    const token: number = ++this.loadToken;
    const cached: SongInfoViewData | undefined = this.presenter.getCachedInfo(this.filePath);
    if (cached !== undefined) {
      this.applyInfo(cached);
      return;
    }
    this.loadInfo(token);
  }

  private applyInfo(info: SongInfoViewData): void {
    this.sampleRateLabel = info.sampleRateLabel;
    this.channelsLabel = info.channelsLabel;
    this.bitDepthLabel = info.bitDepthLabel;
    this.mimeType = info.mimeType;
    if (info.durationMs > 0) {
      this.durationMs = info.durationMs;
    }
    if (info.fileSize > 0) {
      this.fileSize = info.fileSize;
    }
  }

  private async loadInfo(token: number): Promise<void> {
    const info: SongInfoViewData = await this.presenter.loadInfo(this.filePath);
    if (token !== this.loadToken) {
      return;
    }
    this.applyInfo(info);
  }

  private fileName(): string {
    if (this.dlnaConnection) {
      const displayName: string = dlnaDisplayFileName(this.sourcePath);
      if (displayName.length > 0) {
        return displayName;
      }
    }
    return this.presenter.fileName(this.sourcePath, this.title, this.filePath);
  }

  /** 信息页展示来源路径的目录部分；用户目录统一显示为 ~/ 相对路径。 */
  private sourcePathText(): string {
    return this.presenter.sourcePathText(this.sourcePath);
  }

  private fileFormat(): string {
    return this.presenter.fileFormat(this.sourcePath, this.filePath, this.mimeType);
  }

  private durationText(): string {
    return this.durationMs > 0 ? formatDuration(this.durationMs) : I18n.t('unknown');
  }

  private bitrateText(): string {
    if (this.durationMs <= 0 || this.fileSize <= 0) {
      return I18n.t('unknown');
    }
    const kbps: number = Math.round(this.fileSize * 8 / (this.durationMs / 1000) / 1000);
    return I18n.t('format_bitrate', kbps);
  }

  /** 复制「歌名 - 歌手名」；成功后切换为对勾图标并保持到关闭或切歌。 */
  private copySongInfo(): void {
    const text: string = songCopyText(I18n.displaySongTitle(this.title), this.artist);
    const token: number = ++this.copyRequestToken;
    copyPlainText(this.getUIContext(), text, I18n.t('song_info_copied'), I18n.t('song_info_copy_failed'),
      (copied: boolean): void => {
        if (!copied || token !== this.copyRequestToken) {
          return;
        }
        this.getUIContext().animateTo({
          duration: COPY_ICON_SWITCH_MS,
          curve: Theme.EASE
        }, () => {
          this.copied = true;
        });
      });
  }

  private resetCopyState(): void {
    this.copyRequestToken++;
    this.copied = false;
  }

  private resetMigrationTaps(): void {
    this.migrationTapCount = 0;
    this.migrationTapAt = 0;
  }

  /** 连续点击歌曲名 5 次（相邻间隔 ≤1.5s）弹出只读迁移状态诊断。 */
  private onSongTitleTap(): void {
    if (this.migrationStatusLoading) {
      return;
    }
    const now: number = Date.now();
    const result: MigrationTapResult =
      advanceMigrationTapCount(this.migrationTapCount, this.migrationTapAt, now);
    this.migrationTapCount = result.count;
    this.migrationTapAt = result.count > 0 ? now : 0;
    if (!result.triggered) {
      return;
    }
    this.showMigrationStatus();
  }

  private async showMigrationStatus(): Promise<void> {
    if (this.migrationStatusLoading) {
      return;
    }
    const context: common.UIAbilityContext | undefined =
      this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (context === undefined) {
      showAppToast(this.getUIContext(), I18n.t('migration_status_failed'));
      return;
    }
    this.migrationStatusLoading = true;
    try {
      const ids: string[] = this.vm.nasTabController.connections.map(
        (connection: NasConnection): string => connection.id);
      const status: DeviceMigrationStatus = await collectDeviceMigrationStatus(context, ids);
      const message: string = formatDeviceMigrationStatus(status);
      this.getUIContext().showAlertDialog({
        title: I18n.t('migration_status_title'),
        message: message,
        autoCancel: true,
        buttons: [{
          value: I18n.t('close'),
          action: () => {
          }
        }]
      });
    } catch (err) {
      showAppToast(this.getUIContext(), I18n.t('migration_status_failed'));
    } finally {
      this.migrationStatusLoading = false;
    }
  }

  private loadLyricsSource(): void {
    const view: SongInfoLyricsView = this.presenter.lyricsSource(this.songId);
    this.lyricsSourceLabel = view.label;
    this.lyricsPath = view.path;
  }

  private lyricsPathText(): string {
    const filePrefix: string = 'file://docs/storage/Users/currentUser';
    const pathPrefix: string = '/storage/Users/currentUser';
    let path: string = this.lyricsPath;
    if (path.startsWith(filePrefix)) {
      path = path.substring(filePrefix.length);
    } else if (path.startsWith(pathPrefix)) {
      path = path.substring(pathPrefix.length);
    }
    return path;
  }

  private loadCoverSource(): void {
    const liveSong: Song | undefined = this.vm.songById(this.songId);
    const path: string = liveSong !== undefined ? liveSong.coverPath : this.coverPath;
    const view: SongInfoCoverView = this.presenter.coverSource(this.songId, path);
    this.coverMissing = view.missing;
    this.coverSourceLabel = view.label;
  }

  private infoLabelWidth(): number {
    return I18n.isEnglish() ? INFO_LABEL_WIDTH_EN : INFO_LABEL_WIDTH_ZH;
  }

  private gainText(): string {
    if (!this.loudnessReady || !isCalibratedSource(this.loudnessSource)) {
      return I18n.t('gain_not_calibrated');
    }
    const gainDb: number = appliedGain(this.loudnessGainDb, this.loudnessSource,
      this.loudnessPeak, LOUDNESS_TARGET_STANDARD);
    const sign: string = gainDb > 0 ? '+' : '';
    let text: string = `${sign}${gainDb.toFixed(1)} dB`;
    if (!this.vm.volumeBalance) {
      text += I18n.t('gain_disabled_suffix');
    }
    return text;
  }

  private infoValue(value: string): string {
    return value.length > 0 ? value : I18n.t('unknown');
  }

  private infoRowLabel(label: string, value: string): string {
    return `${label}${I18n.t('clause_separator')}${this.infoValue(value)}`;
  }

  @Builder
  InfoMarqueeRow(label: string, value: string) {
    Row() {
      Text(label)
        .width(this.infoLabelWidth())
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_3)
      Text(this.infoValue(value))
        .layoutWeight(1)
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_1)
        .textAlign(TextAlign.End)
        .copyOption(CopyOptions.LocalDevice)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.MARQUEE })
        .marqueeOptions({ start: true, fadeout: true })
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ top: INFO_ROW_PADDING, bottom: INFO_ROW_PADDING })
    .accessibilityText(this.infoRowLabel(label, value))
    .accessibilityGroup(true)
    .accessibilityLevel('yes')
  }

  @Builder
  InfoRowWrap(label: string, value: string) {
    Row() {
      Text(label)
        .width(this.infoLabelWidth())
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_3)
      Text(this.infoValue(value))
        .layoutWeight(1)
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_1)
        .textAlign(TextAlign.End)
        .copyOption(CopyOptions.LocalDevice)
        .wordBreak(WordBreak.BREAK_ALL)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ top: INFO_ROW_PADDING, bottom: INFO_ROW_PADDING })
    .accessibilityText(this.infoRowLabel(label, value))
    .accessibilityGroup(true)
    .accessibilityLevel('yes')
  }

  @Builder
  InfoPathRow(label: string, value: string) {
    Column({ space: INFO_STACK_GAP }) {
      Text(label)
        .width('100%')
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_3)
      Text(this.infoValue(value))
        .width('100%')
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_1)
        .copyOption(CopyOptions.LocalDevice)
        .wordBreak(WordBreak.BREAK_ALL)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ top: INFO_ROW_PADDING, bottom: INFO_ROW_PADDING })
    .accessibilityText(this.infoRowLabel(label, value))
    .accessibilityGroup(true)
    .accessibilityLevel('yes')
  }

  /** 刷新按钮：图标旋转表示搜索中，结束后 Toast 提示结果。 */
  private startCoverSpin(): void {
    this.stopCoverSpin();
    this.coverSpin = 0;
    this.scheduleCoverSpin();
  }

  private scheduleCoverSpin(): void {
    this.coverSpinTimer = setTimeout(() => {
      this.coverSpinTimer = -1;
      this.coverSpin = (this.coverSpin + 12) % 360;
      if (this.coverRefreshing) {
        this.scheduleCoverSpin();
      }
    }, COVER_SPIN_FRAME_MS);
  }

  private stopCoverSpin(): void {
    if (this.coverSpinTimer >= 0) {
      clearTimeout(this.coverSpinTimer);
      this.coverSpinTimer = -1;
    }
    this.coverSpin = 0;
  }

  private async retryCover(): Promise<void> {
    if (this.coverRefreshing) {
      return;
    }
    const token: number = ++this.coverRefreshToken;
    this.coverRefreshing = true;
    this.startCoverSpin();
    let success: boolean = false;
    try {
      const refresh: Promise<boolean> = this.onRefreshCover();
      success = await refresh;
    } catch (err) {
      success = false;
    }
    if (token === this.coverRefreshToken) {
      this.coverRefreshing = false;
      this.stopCoverSpin();
    }
    showAppToast(this.getUIContext(),
      I18n.t(success ? 'cover_refresh_success' : 'cover_refresh_failed'));
  }

  /** “暂无封面”右侧的圆形刷新按钮：覆盖层绘制，不参与行高计算。 */
  @Builder
  CoverRetryOverlay() {
    if (this.coverMissing) {
      Button({ type: ButtonType.Normal, stateEffect: true }) {
        Icon({
          name: 'refresh',
          iconSize: COVER_RETRY_ICON_SIZE,
          color: Theme.TEXT_2,
          strokeWidth: 1.8
        })
          .rotate({ angle: this.coverSpin })
      }
      .width(COVER_RETRY_VISUAL_SIZE)
      .height(COVER_RETRY_VISUAL_SIZE)
      .padding(0)
      .borderRadius(Theme.R_FULL)
      .backgroundColor(Theme.WHITE_08)
      .responseRegion({
        x: -(COVER_RETRY_HIT_SIZE - COVER_RETRY_VISUAL_SIZE) / 2,
        y: -(COVER_RETRY_HIT_SIZE - COVER_RETRY_VISUAL_SIZE) / 2,
        width: COVER_RETRY_HIT_SIZE,
        height: COVER_RETRY_HIT_SIZE
      })
      .accessibilityText(I18n.t('refresh_cover_a11y'))
      .accessibilityDescription(this.coverRefreshing
        ? I18n.t('cover_refreshing_a11y') : '')
      .accessibilityLevel('yes')
      .onClick(() => {
        this.retryCover();
      })
    }
  }

  /** 复制按钮：默认剪贴板图标，复制成功后带切换动画变为对勾并保持到关闭/切歌。 */
  @Builder
  CopyInfoButton() {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.text_clipboard'))
          .fontSize(`${COPY_ICON_SIZE}vp`)
          .fontWeight(FontWeight.Regular)
          .fontColor([Theme.TEXT_2])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
          .width(COPY_ICON_SIZE)
          .height(COPY_ICON_SIZE)
          .opacity(this.copied ? 0 : 1)
          .scale({
            x: this.copied ? COPY_ICON_SWITCH_SCALE : 1,
            y: this.copied ? COPY_ICON_SWITCH_SCALE : 1
          })
          .accessibilityLevel('no')
        SymbolGlyph($r('sys.symbol.checkmark_clipboard'))
          .fontSize(`${COPY_ICON_SIZE}vp`)
          .fontWeight(FontWeight.Medium)
          .fontColor([Theme.TEXT_2])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
          .width(COPY_ICON_SIZE)
          .height(COPY_ICON_SIZE)
          .opacity(this.copied ? 1 : 0)
          .scale({
            x: this.copied ? 1 : COPY_ICON_SWITCH_SCALE,
            y: this.copied ? 1 : COPY_ICON_SWITCH_SCALE
          })
          .accessibilityLevel('no')
      }
    }
    .width(COPY_BUTTON_VISUAL_SIZE)
    .height(COPY_BUTTON_VISUAL_SIZE)
    .padding(0)
    .borderRadius(Theme.R_FULL)
    .backgroundColor(Theme.WHITE_08)
    .responseRegion({
      x: -(COPY_BUTTON_HIT_SIZE - COPY_BUTTON_VISUAL_SIZE) / 2,
      y: -(COPY_BUTTON_HIT_SIZE - COPY_BUTTON_VISUAL_SIZE) / 2,
      width: COPY_BUTTON_HIT_SIZE,
      height: COPY_BUTTON_HIT_SIZE
    })
    .accessibilityText(I18n.t('copy_song_info_a11y'))
    .accessibilityDescription(this.copied ? I18n.t('song_info_copied') : '')
    .accessibilityLevel('yes')
    .onClick(() => {
      this.copySongInfo();
    })
  }

  @Builder
  CoverSourceRow(label: string, value: string) {
    Row() {
      Text(label)
        .width(this.infoLabelWidth())
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_3)
      Text(value.length > 0 ? value : I18n.t('unknown'))
        .layoutWeight(1)
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_1)
        .textAlign(TextAlign.End)
        .copyOption(CopyOptions.LocalDevice)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .padding({ right: this.coverMissing ? COVER_RETRY_VISUAL_SIZE + COVER_RETRY_TEXT_GAP : 0 })
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ top: INFO_ROW_PADDING, bottom: INFO_ROW_PADDING })
    .overlay(this.CoverRetryOverlay(), { align: Alignment.End })
  }

  build() {
    Column() {
      SheetHeader({
        title: $r('app.string.info_title'),
        showBack: this.showBack,
        bottomGap: SHEET_HEADER_BOTTOM_GAP,
        onBack: () => {
          this.onBack();
        },
        onClose: () => {
          this.onClose();
        }
      })

      Row({ space: COPY_BUTTON_GAP }) {
        Column({ space: INFO_SUBTITLE_GAP }) {
          Text(I18n.displaySongTitle(this.title))
            .width('100%')
            .fontSize(Theme.F_LIST_TITLE)
            .fontWeight(FontWeight.Medium)
            .fontColor(Theme.TEXT_1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.MARQUEE })
            .marqueeOptions({ start: true, fadeout: true })
            .onClick(() => {
              this.onSongTitleTap();
            })
          Text(`${I18n.displayArtist(this.artist)} · ${I18n.displayAlbum(this.album)}`)
            .width('100%')
            .fontSize(Theme.F_AUX)
            .fontColor(Theme.TEXT_3)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        this.CopyInfoButton()
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .margin({ bottom: SHEET_SECTION_GAP })

      if (this.remoteOnly) {
        this.InfoRowWrap(I18n.t('info_file_name'), this.fileName())
        SongInfoRow({
          rowLabel: I18n.t('info_file_format'),
          rowValue: this.fileFormat()
        })
        SongInfoRow({
          rowLabel: I18n.t('info_duration'),
          rowValue: this.durationText()
        })
        SongInfoRow({
          rowLabel: I18n.t('info_file_size'),
          rowValue: formatBytes(this.fileSize > 0 ? this.fileSize : this.initialFileSize)
        })
        SongInfoRow({
          rowLabel: I18n.t('info_bitrate'),
          rowValue: this.bitrateText()
        })
        if (this.nasConnectionName.length > 0) {
          SongInfoRow({
            rowLabel: I18n.t('info_connection'),
            rowValue: this.nasConnectionName
          })
        }
        this.InfoPathRow(I18n.t('info_remote_path'),
          this.dlnaConnection ? dlnaDisplayRemotePath(this.sourcePath) : this.sourcePath)
      } else {
        this.InfoRowWrap(I18n.t('info_file_name'), this.fileName())
        SongInfoRow({
          rowLabel: I18n.t('info_file_format'),
          rowValue: this.fileFormat()
        })
        SongInfoRow({
          rowLabel: I18n.t('info_duration'),
          rowValue: this.durationText()
        })
        SongInfoRow({
          rowLabel: I18n.t('info_channels'),
          rowValue: this.channelsLabel
        })
        SongInfoRow({
          rowLabel: I18n.t('info_sample_rate'),
          rowValue: this.sampleRateLabel
        })
        SongInfoRow({
          rowLabel: I18n.t('info_bit_depth'),
          rowValue: this.bitDepthLabel
        })
        SongInfoRow({
          rowLabel: I18n.t('info_file_size'),
          rowValue: formatBytes(this.fileSize > 0 ? this.fileSize : this.initialFileSize)
        })
        SongInfoRow({
          rowLabel: I18n.t('info_bitrate'),
          rowValue: this.bitrateText()
        })
        SongInfoRow({
          rowLabel: I18n.t('info_play_count'),
          rowValue: I18n.plural('play_count', this.playCount)
        })
        SongInfoRow({
          rowLabel: I18n.t('info_volume_gain'),
          rowValue: this.gainText()
        })
        if (!this.cloudOnly) {
          if (this.lyricsPath.length > 0) {
            this.InfoPathRow(I18n.t('info_lyrics_source'), this.lyricsPathText())
          } else {
            SongInfoRow({
              rowLabel: I18n.t('info_lyrics_source'),
              rowValue: this.lyricsSourceLabel
            })
          }
        }
        this.CoverSourceRow(I18n.t('info_cover_source'), this.coverSourceLabel)
        this.InfoMarqueeRow(I18n.t('info_file_path'), this.sourcePathText())
      }
    }
    .width('100%')
    .padding({
      left: SHEET_CONTENT_PADDING,
      right: SHEET_CONTENT_PADDING,
      top: SHEET_CONTENT_PADDING,
      bottom: SHEET_CONTENT_PADDING
    })
  }
}
