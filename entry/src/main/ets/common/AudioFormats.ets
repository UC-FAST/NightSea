import { fileExtension } from './FolderPath';

/** 从 MIME 取带点扩展名（分享文件命名用）；未知类型返回空串。 */
export function extensionWithDotFromMime(mime: string): string {
  const normalized: string = mime.trim().toLowerCase();
  if (normalized === 'audio/mpeg' || normalized === 'audio/mp3') {
    return '.mp3';
  }
  if (normalized === 'audio/flac' || normalized === 'audio/x-flac') {
    return '.flac';
  }
  if (normalized === 'audio/mp4' || normalized === 'audio/x-m4a' || normalized === 'audio/m4a') {
    return '.m4a';
  }
  if (normalized === 'audio/aac' || normalized === 'audio/aacp' || normalized === 'audio/mp4a-latm') {
    return '.aac';
  }
  if (normalized === 'audio/ogg' || normalized === 'application/ogg') {
    return '.ogg';
  }
  if (normalized === 'audio/opus') {
    return '.opus';
  }
  if (normalized === 'audio/wav' || normalized === 'audio/x-wav' || normalized === 'audio/wave') {
    return '.wav';
  }
  if (normalized === 'audio/amr') {
    return '.amr';
  }
  if (normalized === 'audio/x-ms-wma' || normalized === 'audio/wma') {
    return '.wma';
  }
  return '';
}

/** 从文件名/MIME 推断音频扩展名，未知时回退 mp3（NAS 导入命名用）。 */
export function guessAudioExtension(name: string, mimeType: string): string {
  const fromName: string = fileExtension(name);
  if (fromName.length > 0) {
    return fromName;
  }
  const mime: string = mimeType.toLowerCase();
  if (mime.indexOf('flac') >= 0) {
    return 'flac';
  }
  if (mime.indexOf('wav') >= 0) {
    return 'wav';
  }
  if (mime.indexOf('m4a') >= 0 || mime.indexOf('mp4') >= 0) {
    return 'm4a';
  }
  if (mime.indexOf('aac') >= 0) {
    return 'aac';
  }
  if (mime.indexOf('opus') >= 0) {
    return 'opus';
  }
  if (mime.indexOf('ogg') >= 0) {
    return 'ogg';
  }
  return 'mp3';
}

/** 按扩展名给出上传 Content-Type；未知类型回退二进制流。 */
export function mimeFromAudioExtension(fileName: string): string {
  switch (fileExtension(fileName)) {
    case 'mp3':
      return 'audio/mpeg';
    case 'flac':
      return 'audio/flac';
    case 'wav':
      return 'audio/wav';
    case 'm4a':
    case 'mp4':
      return 'audio/mp4';
    case 'aac':
      return 'audio/aac';
    case 'ogg':
    case 'oga':
      return 'audio/ogg';
    case 'opus':
      return 'audio/opus';
    default:
      return 'application/octet-stream';
  }
}

/** 响度标签无法从文件尾扫描的封装格式（与 AudioTagService 的 endsWith 列表一致）。 */
export function isHeaderOnlyLoudnessTagFormat(path: string): boolean {
  const ext: string = fileExtension(path);
  return ext === 'flac' || ext === 'ogg' || ext === 'opus' || ext === 'wav' || ext === 'aac';
}
