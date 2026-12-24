import { I18n } from '../common/I18n';
import { decodeUriComponentSafe, fileExtension, fileNameOf } from '../common/FolderPath';
import { LibraryStorageService } from '../service/LibraryStorageService';
import { LibraryDataAccess } from '../service/storage/LibraryDataAccess';
import { LyricsSource } from '../service/storage/LyricsSource';
import { CoverSource } from '../service/storage/CoverMetadataStore';
import { MusicFolderService } from '../service/MusicFolderService';
import { SongFileInfoService, SongFileTechnicalInfo } from '../service/SongFileInfoService';

export class SongInfoViewData {
  sampleRateLabel: string = '';
  channelsLabel: string = '';
  bitDepthLabel: string = '';
  mimeType: string = '';
  durationMs: number = 0;
  fileSize: number = 0;
}

export class SongInfoLyricsView {
  label: string = '';
  path: string = '';
}

export class SongInfoCoverView {
  label: string = '';
  missing: boolean = false;
}

export class SongInfoPresenter {
  getCachedInfo(filePath: string): SongInfoViewData | undefined {
    const info: SongFileTechnicalInfo | undefined = SongFileInfoService.getValid(filePath);
    return info !== undefined ? this.toViewData(info) : undefined;
  }

  async loadInfo(filePath: string): Promise<SongInfoViewData> {
    return this.toViewData(await SongFileInfoService.load(filePath));
  }

  fileName(sourcePath: string, title: string, filePath: string): string {
    if (sourcePath.length > 0) {
      const sourceName: string = fileNameOf(sourcePath);
      if (sourceName.length > 0) {
        return sourceName;
      }
    }
    const displayTitle: string = I18n.displaySongTitle(title);
    if (displayTitle.length === 0) {
      return I18n.t('unknown');
    }
    const extension: string = fileExtension(filePath).toUpperCase();
    if (extension.length === 0) {
      return displayTitle;
    }
    return `${displayTitle}.${extension.toLowerCase()}`;
  }

  sourcePathText(sourcePath: string): string {
    let path: string = decodeUriComponentSafe(sourcePath);
    path = MusicFolderService.displayUserPath(path);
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

  fileFormat(sourcePath: string, filePath: string, mimeType: string): string {
    const path: string = sourcePath.length > 0 ? sourcePath : filePath;
    const extension: string = fileExtension(path).toUpperCase();
    if (extension.length > 0 && mimeType.length > 0) {
      return I18n.t('format_file_format', extension, mimeType);
    }
    if (extension.length > 0) {
      return extension;
    }
    return mimeType.length > 0 ? mimeType : I18n.t('unknown');
  }

  lyricsSource(songId: string): SongInfoLyricsView {
    const view: SongInfoLyricsView = new SongInfoLyricsView();
    const cache: LibraryDataAccess = LibraryStorageService.getInstance().data;
    if (cache.lyrics.isLyricsUserCleared(songId)) {
      view.label = I18n.t('lyrics_source_cleared');
      view.path = '';
      return view;
    }
    const source: LyricsSource = cache.lyrics.getLyricsSource(songId);
    if (source.type === 'local') {
      view.label = I18n.t('source_local_lyrics');
      view.path = source.detail;
      return view;
    }
    if (source.type === 'api') {
      const name: string = this.apiName(source.detail);
      view.label = name.length > 0 ? name : I18n.t('source_online_lyrics');
      view.path = '';
      return view;
    }
    view.path = '';
    if (cache.lyrics.hasLyrics(songId)) {
      view.label = I18n.t('source_cached_unknown');
    } else if (cache.lyrics.isLyricsMissed(songId)) {
      view.label = I18n.t('no_lyrics');
    } else {
      view.label = I18n.t('source_not_loaded');
    }
    return view;
  }

  coverSource(songId: string, coverPath: string): SongInfoCoverView {
    const view: SongInfoCoverView = new SongInfoCoverView();
    const cache: LibraryDataAccess = LibraryStorageService.getInstance().data;
    if (coverPath.length === 0 || !cache.songs.hasFile(coverPath)) {
      view.missing = cache.cover.isCoverMissed(songId);
      view.label = view.missing ? I18n.t('source_no_cover') : I18n.t('source_not_loaded');
      return view;
    }
    view.missing = false;
    const source: CoverSource = cache.cover.getCoverSource(songId);
    if (source.type === 'local') {
      view.label = I18n.t('source_embedded_cover');
      return view;
    }
    if (source.type === 'api') {
      const name: string = this.coverSourceName(source.detail);
      view.label = name.length > 0 ? name : I18n.t('source_online_cover');
      return view;
    }
    if (source.type === 'cloud') {
      view.label = I18n.t('source_cloud_sync');
      return view;
    }
    view.label = I18n.t('source_cached_unknown');
    return view;
  }

  private toViewData(info: SongFileTechnicalInfo): SongInfoViewData {
    const view: SongInfoViewData = new SongInfoViewData();
    view.sampleRateLabel = this.formatSampleRate(info.sampleRate);
    view.channelsLabel = this.formatChannels(info.channels);
    view.bitDepthLabel = this.formatBitDepth(info.bitDepth);
    view.mimeType = info.mimeType;
    view.durationMs = info.durationMs;
    view.fileSize = info.fileSize;
    return view;
  }

  private formatSampleRate(rate: number): string {
    if (rate <= 0) {
      return I18n.t('unknown');
    }
    const khz: number = rate / 1000;
    const khzText: string = Number.isInteger(khz) ? khz.toFixed(0) : khz.toFixed(1);
    return I18n.t('format_sample_rate', khzText, rate);
  }

  private formatChannels(channels: number): string {
    if (channels <= 0) {
      return I18n.t('unknown');
    }
    if (channels === 1) {
      return I18n.t('format_channel_one', channels);
    }
    return I18n.t('format_channels', channels);
  }

  private formatBitDepth(bitDepth: number): string {
    if (bitDepth <= 0) {
      return I18n.t('unknown');
    }
    return I18n.t('format_bit_depth', bitDepth);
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

}
