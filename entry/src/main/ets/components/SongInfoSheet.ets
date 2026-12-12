import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { Icon } from '../common/Icons';
import { copyPlainText } from '../common/Clipboard';
import { showAppToast } from '../common/Toast';
import { formatBytes, formatDuration } from '../model/Song';
import { COVER_SPIN_FRAME_MS, DEBUG_TAP_RESET_MS } from '../common/Timing';
import { SHEET_CONTENT_PADDING, SHEET_HEADER_BOTTOM_GAP, SHEET_SECTION_GAP } from '../common/LayoutConstants';
import {
  SongInfoCoverView, SongInfoLyricsView, SongInfoPresenter, SongInfoViewData
} from '../viewmodel/SongInfoPresenter';
import { SheetHeader } from './SheetHeader';
import { SongDebugDialog } from './SongDebugDialog';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';
import { Song } from '../model/Song';
import { appliedGain, isCalibratedSource } from '../service/audio/AudioLoudnessMath';

const INFO_LABEL_WIDTH_ZH: number = 76;
const INFO_LABEL_WIDTH_EN: number = 104;
const INFO_ROW_PADDING: number = 7;
const INFO_STACK_GAP: number = 4;
const INFO_SUBTITLE_GAP: number = 2;
const COVER_RETRY_VISUAL_SIZE: number = 24;
const COVER_RETRY_HIT_SIZE: number = 36;
const COVER_RETRY_ICON_SIZE: number = 14;
const COVER_RETRY_TEXT_GAP: number = 6;
const TITLE_TAP_COUNT: number = 5;


/** 歌曲信息窗口：文件和音频技术信息在组件内部异步读取，避免外层 Sheet 不随状态刷新。 */
@ComponentV2
export struct SongInfoSheet {
  @Require @Param vm: PlayerViewModel;
  @Param songId: string = '';
  @Param title: string = '';
  @Param artist: string = '';
  @Param album: string = '';
  @Param contentHash: string = '';
  @Param filePath: string = '';
  @Param sourcePath: string = '';
  @Param coverPath: string = '';
  @Param initialDurationMs: number = 0;
  @Param initialFileSize: number = 0;
  @Param playCount: number = 0;
  @Param cloudOnly: boolean = false;
  /** NAS 在线歌曲：只展示远端文件信息，不读取本地技术信息。 */
  @Param onlineOnly: boolean = false;
  @Param onlineConnectionName: string = '';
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
  @Local private mimeType: string = '';
  @Local private lyricsSourceLabel: string = '';
  @Local private lyricsPath: string = '';
  @Local private coverSourceLabel: string = '';
  @Local private coverMissing: boolean = false;
  @Local private coverRefreshing: boolean = false;
  @Local private coverSpin: number = 0;
  private coverSpinTimer: number = -1;
  private coverRefreshToken: number = 0;
  private loadToken: number = 0;
  private lastSongId: string = '';
  private presenter: SongInfoPresenter = new SongInfoPresenter();
  private titleTapCount: number = 0;
  private titleTapTimer: number = -1;
  private debugController: CustomDialogController | undefined = undefined;

  aboutToAppear(): void {
    this.lastSongId = this.songId;
    this.resetAndLoad();
  }

  aboutToDisappear(): void {
    this.loadToken++;
    this.coverRefreshToken++;
    this.stopCoverSpin();
    this.resetTitleTaps();
    this.closeDebugDialog();
  }

  @Monitor('songId')
  onSongChanged(mon?: IMonitor): void {
    if (this.songId === this.lastSongId) {
      return;
    }
    this.lastSongId = this.songId;
    this.resetTitleTaps();
    this.closeDebugDialog();
    this.resetAndLoad();
  }

  @Monitor('vm.lyricsSourceSignature')
  onSourceVersionChanged(mon?: IMonitor): void {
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
    this.mimeType = '';
    this.coverSourceLabel = '';
    this.coverMissing = false;
    if (this.onlineOnly) {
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

  /** 长按标题：把歌名写入系统剪贴板。 */
  private copyTitle(): void {
    copyPlainText(this.getUIContext(), I18n.displaySongTitle(this.title),
      I18n.t('song_title_copied'), I18n.t('song_title_copy_failed'));
  }

  /** 连续点击标题 5 次打开调试信息；间隔超时后重新计数。 */
  private onTitleTap(): void {
    if (this.titleTapTimer >= 0) {
      clearTimeout(this.titleTapTimer);
      this.titleTapTimer = -1;
    }
    this.titleTapCount++;
    if (this.titleTapCount >= TITLE_TAP_COUNT) {
      this.titleTapCount = 0;
      this.openSongDebugDialog();
      return;
    }
    this.titleTapTimer = setTimeout(() => {
      this.titleTapTimer = -1;
      this.titleTapCount = 0;
    }, DEBUG_TAP_RESET_MS);
  }

  private resetTitleTaps(): void {
    if (this.titleTapTimer >= 0) {
      clearTimeout(this.titleTapTimer);
      this.titleTapTimer = -1;
    }
    this.titleTapCount = 0;
  }

  private openSongDebugDialog(): void {
    const infoText: string = this.presenter.debugInfoText(this.songId);
    this.closeDebugDialog();
    this.debugController = new CustomDialogController({
      builder: SongDebugDialog({
        songTitle: I18n.displaySongTitle(this.title),
        songId: this.songId,
        contentHash: this.contentHash.length > 0
          ? this.contentHash : I18n.t('content_hash_not_computed'),
        migrationInfo: infoText
      }),
      autoCancel: true,
      alignment: DialogAlignment.Center,
      customStyle: true
    });
    this.debugController.open();
  }

  private closeDebugDialog(): void {
    const controller: CustomDialogController | undefined = this.debugController;
    this.debugController = undefined;
    if (controller === undefined) {
      return;
    }
    try {
      controller.close();
    } catch (err) { // silent-ok: 对话框可能已被外部点击关闭，忽略重复关闭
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
      this.loudnessPeak, this.vm.volumeBalanceTarget);
    const sign: string = gainDb > 0 ? '+' : '';
    const value: string = `${sign}${gainDb.toFixed(1)} dB`;
    const source: string = this.gainSourceText();
    let text: string = I18n.isEnglish() ? `${value} (${source})` : `${value}（${source}）`;
    if (!this.vm.volumeBalance) {
      text += I18n.t('gain_disabled_suffix');
    }
    return text;
  }

  private gainSourceText(): string {
    const source: string = this.loudnessSource.toUpperCase();
    if (source.startsWith('REPLAYGAIN')) {
      return I18n.t('gain_source_replaygain');
    }
    if (source.startsWith('R128')) {
      return I18n.t('gain_source_r128');
    }
    if (source.startsWith('MEASURED')) {
      return I18n.t('gain_source_measured');
    }
    return I18n.t('gain_source_calibrated');
  }

  private infoValue(value: string): string {
    return value.length > 0 ? value : I18n.t('unknown');
  }

  private infoRowLabel(label: string, value: string): string {
    return `${label}${I18n.t('clause_separator')}${this.infoValue(value)}`;
  }

  @Builder
  InfoRow(label: string, value: string) {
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
        .textOverflow({ overflow: TextOverflow.Ellipsis })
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
      Row() {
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
      .borderRadius(Theme.R_FULL)
      .backgroundColor(Theme.WHITE_08)
      .justifyContent(FlexAlign.Center)
      .responseRegion({
        x: -(COVER_RETRY_HIT_SIZE - COVER_RETRY_VISUAL_SIZE) / 2,
        y: -(COVER_RETRY_HIT_SIZE - COVER_RETRY_VISUAL_SIZE) / 2,
        width: COVER_RETRY_HIT_SIZE,
        height: COVER_RETRY_HIT_SIZE
      })
      .accessibilityText(I18n.t('refresh_cover_a11y'))
      .accessibilityDescription(this.coverRefreshing
        ? I18n.t('cover_refreshing_a11y') : '')
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityLevel('yes')
      .onClick(() => {
        this.retryCover();
      })
    }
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

      Column({ space: INFO_SUBTITLE_GAP }) {
        Text(I18n.displaySongTitle(this.title))
          .width('100%')
          .fontSize(Theme.F_LIST_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.TEXT_1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.MARQUEE })
          .marqueeOptions({ start: true, fadeout: true })
          .gesture(LongPressGesture({ repeat: false, duration: Theme.LONG_PRESS_MS })
            .onAction(() => {
              this.copyTitle();
            }))
          .accessibilityCustomActions([{
            name: I18n.t('copy_song_title_a11y'),
            onAction: () => {
              this.copyTitle();
            }
          }])
          .onClick(() => {
            this.onTitleTap();
          })
        Text(`${I18n.displayArtist(this.artist)} · ${I18n.displayAlbum(this.album)}`)
          .width('100%')
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.TEXT_3)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .margin({ bottom: SHEET_SECTION_GAP })

      if (this.onlineOnly) {
        this.InfoRowWrap(I18n.t('info_file_name'), this.fileName())
        this.InfoRow(I18n.t('info_file_format'), this.fileFormat())
        this.InfoRow(I18n.t('info_duration'), this.durationText())
        this.InfoRow(I18n.t('info_file_size'), formatBytes(this.fileSize > 0 ? this.fileSize : this.initialFileSize))
        this.InfoRow(I18n.t('info_bitrate'), this.bitrateText())
        if (this.onlineConnectionName.length > 0) {
          this.InfoRow(I18n.t('info_connection'), this.onlineConnectionName)
        }
        this.InfoPathRow(I18n.t('info_remote_path'), this.sourcePath)
      } else {
        this.InfoRowWrap(I18n.t('info_file_name'), this.fileName())
        this.InfoRow(I18n.t('info_file_format'), this.fileFormat())
        this.InfoRow(I18n.t('info_duration'), this.durationText())
        this.InfoRow(I18n.t('info_sample_rate'), this.sampleRateLabel)
        this.InfoRow(I18n.t('info_file_size'), formatBytes(this.fileSize > 0 ? this.fileSize : this.initialFileSize))
        this.InfoRow(I18n.t('info_bitrate'), this.bitrateText())
        this.InfoRow(I18n.t('info_play_count'), I18n.plural('play_count', this.playCount))
        if (!this.cloudOnly) {
          this.InfoRow(I18n.t('info_volume_gain'), this.gainText())
          if (this.lyricsPath.length > 0) {
            this.InfoPathRow(I18n.t('info_lyrics_source'), this.lyricsPathText())
          } else {
            this.InfoRow(I18n.t('info_lyrics_source'), this.lyricsSourceLabel)
          }
        }
        this.CoverSourceRow(I18n.t('info_cover_source'), this.coverSourceLabel)
        this.InfoRow(I18n.t('info_file_path'), this.sourcePathText())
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
