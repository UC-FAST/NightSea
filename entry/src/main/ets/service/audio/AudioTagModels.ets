/** 通用音频标签结果；MP3/FLAC/OGG 共用，避免各解析器重复定义字段。 */
export class AudioCoverData {
  mimeType: string = '';
  data: Uint8Array = new Uint8Array(0);
}

export class AudioTagInfo {
  title: string = '';
  artist: string = '';
  album: string = '';
  durationMs: number = 0;
  cover: AudioCoverData | undefined = undefined;
}
