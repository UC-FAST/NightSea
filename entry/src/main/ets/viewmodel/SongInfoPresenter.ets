import { I18n } from '../common/I18n';
import { decodeUriComponentSafe } from '../common/FolderPath';
import { hasLyricsRomaji, hasLyricsTranslation } from '../model/Lyrics';
import { CacheService, LyricsSource } from '../service/CacheService';
import { CacheAccess } from '../service/cache/CacheAccess';
import { CoverSource } from '../service/cache/CoverMetadataStore';
import { MusicFolderService } from '../service/MusicFolderService';
import { SongInfoService, SongTechnicalInfo } from '../service/SongInfoService';

export class SongInfoViewData {
  sampleRateLabel: string = '';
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
    const info: SongTechnicalInfo | undefined = SongInfoService.getValid(filePath);
    return info !== undefined ? this.toViewData(info) : undefined;
  }

  async loadInfo(filePath: string): Promise<SongInfoViewData> {
    return this.toViewData(await SongInfoService.load(filePath));
  }

  fileName(sourcePath: string, title: string, filePath: string): string {
    if (sourcePath.length > 0) {
      const sourceName: string = SongInfoService.fileName(sourcePath);
      if (sourceName.length > 0) {
        return sourceName;
      }
    }
    const displayTitle: string = I18n.displaySongTitle(title);
    if (displayTitle.length === 0) {
      return I18n.t('unknown');
    }
    const extension: string = SongInfoService.extension(filePath);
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
    const extension: string = SongInfoService.extension(path);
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
    const cache: CacheAccess = CacheService.getInstance().data;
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
      if (name.length === 0) {
        view.label = I18n.t('source_online_lyrics');
      } else if (source.detail === 'netease' || source.detail === 'qq') {
        const content: string = cache.lyrics.loadLyrics(songId);
        let label: string = name;
        if (hasLyricsTranslation(content)) {
          label += I18n.t('lyrics_translation_badge');
        }
        if (hasLyricsRomaji(content)) {
          label += I18n.t('lyrics_romaji_badge');
        }
        view.label = label;
      } else {
        view.label = name;
      }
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
    const cache: CacheAccess = CacheService.getInstance().data;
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

  private toViewData(info: SongTechnicalInfo): SongInfoViewData {
    const view: SongInfoViewData = new SongInfoViewData();
    view.sampleRateLabel = this.formatSampleRate(info.sampleRate);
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
