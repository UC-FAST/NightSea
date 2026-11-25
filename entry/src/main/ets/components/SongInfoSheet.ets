import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { Icon } from '../common/Icons';
import { copyPlainText } from '../common/Clipboard';
import { showAppToast } from '../common/Toast';
import { formatBytes, formatDuration } from '../model/Song';
import { SongInfoService, SongTechnicalInfo } from '../service/SongInfoService';
import { CacheService, LyricsSource } from '../service/CacheService';
import { CoverSource } from '../service/cache/CoverMetadataStore';
import { MusicFolderService } from '../service/MusicFolderService';
import { SongIdDebugInfo, SongIdDebugService } from '../service/SongIdDebugService';
import { SheetHeader } from './SheetHeader';
import { SongDebugDialog } from './SongDebugDialog';

const INFO_LABEL_WIDTH_ZH: number = 76;
const INFO_LABEL_WIDTH_EN: number = 104;
const INFO_ROW_PADDING: number = 7;
const INFO_STACK_GAP: number = 4;
const SHEET_HEADER_BOTTOM_GAP: number = 8;
const INFO_SUBTITLE_GAP: number = 2;
const INFO_SECTION_GAP: number = 12;
const INFO_CONTENT_PADDING: number = 24;
const COVER_RETRY_VISUAL_SIZE: number = 24;
const COVER_RETRY_HIT_SIZE: number = 36;
const COVER_RETRY_ICON_SIZE: number = 14;
const COVER_RETRY_TEXT_GAP: number = 6;
const TITLE_TAP_COUNT: number = 5;
const TITLE_TAP_RESET_MS: number = 1500;

/** 歌曲信息窗口：文件和音频技术信息在组件内部异步读取，避免外层 Sheet 不随状态刷新。 */
@Component
export struct SongInfoSheet {
  @Prop @Watch('onSongChanged') songId: string = '';
  @Prop title: string = '';
  @Prop artist: string = '';
  @Prop album: string = '';
  @Prop contentHash: string = '';
  @Prop filePath: string = '';
  @Prop sourcePath: string = '';
  @Prop coverPath: string = '';
  @Prop initialDurationMs: number = 0;
  @Prop initialFileSize: number = 0;
  @Prop playCount: number = 0;
  @Prop cloudOnly: boolean = false;
  @Prop @Watch('onSourceVersionChanged') sourceVersion: number = 0;
  @Prop @Watch('onCoverVersionChanged') coverVersion: number = 0;
  /** 曲库版本：同步/导入/删除后重新校验并加载面板数据。 */
  @Prop @Watch('onLibraryVersionChanged') libraryVersion: number = 0;
  @Prop loudnessGainDb: number = 0;
  @Prop loudnessReady: boolean = false;
  @Prop loudnessSource: string = '';
  @Prop volumeBalance: boolean = false;
  /** 仅作为刷新触发器：自适应增益学习完成后父组件会重新传值。 */
  @Prop loudnessVersion: number = 0;
  @Prop showBack: boolean = false;
  @StorageProp('languageVersion') @Watch('onLanguageChanged') private languageVersion: number = 0;
  onClose: () => void = () => {
  };
  onBack: () => void = () => {
  };
  /** “暂无封面”右侧的刷新按钮：手动重试在线封面。 */
  onRefreshCover: () => Promise<boolean> = () => Promise.resolve(false);
  @State private durationMs: number = 0;
  @State private fileSize: number = 0;
  @State private sampleRateLabel: string = '';
  @State private mimeType: string = '';
  @State private lyricsSourceLabel: string = '';
  @State private lyricsPath: string = '';
  @State private coverSourceLabel: string = '';
  @State private coverMissing: boolean = false;
  @State private coverRefreshing: boolean = false;
  @State private coverSpin: number = 0;
  private coverSpinTimer: number = -1;
  private coverRefreshToken: number = 0;
  private loadToken: number = 0;
  private lastSongId: string = '';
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

  onSongChanged(): void {
    if (this.songId === this.lastSongId) {
      return;
    }
    this.lastSongId = this.songId;
    this.resetTitleTaps();
    this.closeDebugDialog();
    this.resetAndLoad();
  }

  onSourceVersionChanged(): void {
    this.loadLyricsSource();
  }

  onCoverVersionChanged(): void {
    this.loadCoverSource();
  }

  onLibraryVersionChanged(): void {
    this.resetAndLoad();
  }

  onLanguageChanged(): void {
    this.resetAndLoad();
  }

  private resetAndLoad(): void {
    this.durationMs = this.initialDurationMs;
    this.fileSize = this.initialFileSize;
    this.sampleRateLabel = I18n.t('unknown');
    this.mimeType = '';
    this.coverSourceLabel = '';
    this.loadLyricsSource();
    this.loadCoverSource();
    const token: number = ++this.loadToken;
    const cached: SongTechnicalInfo | undefined = SongInfoService.getValid(this.filePath);
    if (cached !== undefined) {
      this.applyInfo(cached);
      return;
    }
    this.loadInfo(token);
  }

  private applyInfo(info: SongTechnicalInfo): void {
    this.sampleRateLabel = this.formatSampleRate(info.sampleRate);
    this.mimeType = info.mimeType;
    if (info.durationMs > 0) {
      this.durationMs = info.durationMs;
    }
    if (info.fileSize > 0) {
      this.fileSize = info.fileSize;
    }
  }

  private async loadInfo(token: number): Promise<void> {
    const info: SongTechnicalInfo = await SongInfoService.load(this.filePath);
    if (token !== this.loadToken) {
      return;
    }
    this.applyInfo(info);
  }

  private formatSampleRate(rate: number): string {
    if (rate <= 0) {
      return I18n.t('unknown');
    }
    const khz: number = rate / 1000;
    const khzText: string = Number.isInteger(khz) ? khz.toFixed(0) : khz.toFixed(1);
    return I18n.t('format_sample_rate', khzText, rate);
  }

  private fileName(): string {
    if (this.sourcePath.length > 0) {
      const sourceName: string = SongInfoService.fileName(this.sourcePath);
      if (sourceName.length > 0) {
        return sourceName;
      }
    }
    const title: string = I18n.displaySongTitle(this.title);
    if (title.length === 0) {
      return I18n.t('unknown');
    }
    const extension: string = SongInfoService.extension(this.filePath);
    if (extension.length === 0) {
      return title;
    }
    return `${title}.${extension.toLowerCase()}`;
  }

  /** 信息页展示来源路径的目录部分；用户目录统一显示为 ~/ 相对路径。 */
  private sourcePathText(): string {
    let path: string = this.sourcePath;
    try {
      // 来源路径是 URI：把 %20、中文等百分号转义还原成可读字符
      path = decodeURIComponent(path);
    } catch (err) {
      // 非法转义时保留原路径，避免信息页加载失败
    }
    path = MusicFolderService.displayUserPath(path);
    // 只保留目录，隐藏文件名
    const slash: number = Math.max(path.lastIndexOf('/'), path.lastIndexOf('\\'));
    if (slash < 0) {
      return '';
    }
    if (path.startsWith('~/') && slash === 1) {
      return '~/';
    }
    if (slash === 0) {
      return path.substring(0, 1);
    }
    return MusicFolderService.ensureTrailingSlash(path.substring(0, slash));
  }

  private fileFormat(): string {
    const path: string = this.sourcePath.length > 0 ? this.sourcePath : this.filePath;
    const extension: string = SongInfoService.extension(path);
    if (extension.length > 0 && this.mimeType.length > 0) {
      return I18n.t('format_file_format', extension, this.mimeType);
    }
    if (extension.length > 0) {
      return extension;
    }
    return this.mimeType.length > 0 ? this.mimeType : I18n.t('unknown');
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
    }, TITLE_TAP_RESET_MS);
  }

  private resetTitleTaps(): void {
    if (this.titleTapTimer >= 0) {
      clearTimeout(this.titleTapTimer);
      this.titleTapTimer = -1;
    }
    this.titleTapCount = 0;
  }

  private openSongDebugDialog(): void {
    const info: SongIdDebugInfo = SongIdDebugService.collect(this.songId);
    this.closeDebugDialog();
    this.debugController = new CustomDialogController({
      builder: SongDebugDialog({
        songTitle: I18n.displaySongTitle(this.title),
        songId: this.songId,
        contentHash: this.contentHash.length > 0
          ? this.contentHash : I18n.t('content_hash_not_computed'),
        migrationInfo: this.debugInfoText(info)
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
    } catch (err) {
      // 对话框可能已被外部点击关闭，忽略重复关闭
    }
  }

  private schemeText(scheme: number): string {
    return scheme >= 2
      ? I18n.t('debug_scheme_done', scheme)
      : I18n.t('debug_scheme_pending', scheme);
  }

  private idFormatText(info: SongIdDebugInfo): string {
    if (info.isUuid) {
      return I18n.t('debug_id_format_uuid');
    }
    if (info.songId.length === 0) {
      return I18n.t('debug_id_format_empty');
    }
    return I18n.t('debug_id_format_legacy');
  }

  private debugInfoText(info: SongIdDebugInfo): string {
    const lines: string[] = [];
    lines.push(I18n.t('debug_id_format_line', this.idFormatText(info)));
    lines.push(I18n.t('debug_playlist_scheme_line', this.schemeText(info.playlistScheme)));
    return lines.join('\n');
  }

  private loadLyricsSource(): void {
    const cache: CacheService = CacheService.getInstance();
    const source: LyricsSource = cache.getLyricsSource(this.songId);
    if (source.type === 'local') {
      this.lyricsSourceLabel = I18n.t('source_local_lyrics');
      this.lyricsPath = source.detail;
      return;
    }
    if (source.type === 'api') {
      const name: string = this.apiName(source.detail);
      this.lyricsSourceLabel = name.length > 0 ? name : I18n.t('source_online_lyrics');
      this.lyricsPath = '';
      return;
    }
    this.lyricsPath = '';
    if (cache.hasLyrics(this.songId)) {
      this.lyricsSourceLabel = I18n.t('source_cached_unknown');
    } else if (cache.isLyricsMissed(this.songId)) {
      this.lyricsSourceLabel = I18n.t('no_lyrics');
    } else {
      this.lyricsSourceLabel = I18n.t('source_not_loaded');
    }
  }

  private apiName(source: string): string {
    if (source === 'netease') {
      return I18n.t('source_netease');
    }
    if (source === 'lrclib') {
      return I18n.t('source_lrclib');
    }
    if (source === 'qq') {
      return I18n.t('source_qq');
    }
    return source;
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
    const cache: CacheService = CacheService.getInstance();
    if (this.coverPath.length === 0 || !cache.hasFile(this.coverPath)) {
      this.coverMissing = cache.isCoverMissed(this.songId);
      this.coverSourceLabel = this.coverMissing
        ? I18n.t('source_no_cover') : I18n.t('source_not_loaded');
      return;
    }
    this.coverMissing = false;
    const source: CoverSource = cache.getCoverSource(this.songId);
    if (source.type === 'local') {
      this.coverSourceLabel = I18n.t('source_embedded_cover');
      return;
    }
    if (source.type === 'api') {
      const name: string = this.coverSourceName(source.detail);
      this.coverSourceLabel = name.length > 0 ? name : I18n.t('source_online_cover');
      return;
    }
    if (source.type === 'cloud') {
      this.coverSourceLabel = I18n.t('source_cloud_sync');
      return;
    }
    this.coverSourceLabel = I18n.t('source_cached_unknown');
  }

  private infoLabelWidth(): number {
    return I18n.isEnglish() ? INFO_LABEL_WIDTH_EN : INFO_LABEL_WIDTH_ZH;
  }

  private gainText(): string {
    if (!this.loudnessReady) {
      return I18n.t('gain_not_calibrated');
    }
    const sign: string = this.loudnessGainDb > 0 ? '+' : '';
    const value: string = `${sign}${this.loudnessGainDb.toFixed(1)} dB`;
    const source: string = this.gainSourceText();
    let text: string = I18n.isEnglish() ? `${value} (${source})` : `${value}（${source}）`;
    if (!this.volumeBalance) {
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
    if (this.loudnessSource === 'measured') {
      return I18n.t('gain_source_measured');
    }
    return I18n.t('gain_source_calibrated');
  }

  private coverSourceName(source: string): string {
    if (source === 'netease') {
      return I18n.t('source_netease');
    }
    if (source === 'qq') {
      return I18n.t('source_qq');
    }
    if (source === 'itunes') {
      return I18n.t('source_itunes');
    }
    return source;
  }

  @Builder
  InfoRow(label: string, value: string) {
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
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ top: INFO_ROW_PADDING, bottom: INFO_ROW_PADDING })
  }

  @Builder
  InfoRowWrap(label: string, value: string) {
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
        .wordBreak(WordBreak.BREAK_ALL)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ top: INFO_ROW_PADDING, bottom: INFO_ROW_PADDING })
  }

  @Builder
  InfoPathRow(label: string, value: string) {
    Column({ space: INFO_STACK_GAP }) {
      Text(label)
        .width('100%')
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_3)
      Text(value.length > 0 ? value : I18n.t('unknown'))
        .width('100%')
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_1)
        .copyOption(CopyOptions.LocalDevice)
        .wordBreak(WordBreak.BREAK_ALL)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ top: INFO_ROW_PADDING, bottom: INFO_ROW_PADDING })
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
    }, 30);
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
      success = await this.onRefreshCover();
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
      .margin({ bottom: INFO_SECTION_GAP })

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
    .width('100%')
    .padding({
      left: INFO_CONTENT_PADDING,
      right: INFO_CONTENT_PADDING,
      top: INFO_CONTENT_PADDING,
      bottom: INFO_CONTENT_PADDING
    })
  }
}
