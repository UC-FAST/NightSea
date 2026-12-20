import { Song } from '../../model/Song';
import { ContinuationSnapshot } from '../../model/ContinuationSnapshot';
import { MusicFolderService } from '../../service/MusicFolderService';
import { canonicalRemoteSourceValue } from '../../common/RemoteSourcePrefix';

const CONTINUE_MATCH_DURATION_TOLERANCE_MS: number = 2000;

/** 接续快照匹配：内容指纹优先，其次 id/来源路径/标题/大小+时长兜底。 */
export class ContinuationMatcher {
  private getSongs: () => Song[];
  private isBlocklisted: (id: string) => boolean;
  private songById: (id: string) => Song | undefined;

  constructor(getSongs: () => Song[],
    isBlocklisted: (id: string) => boolean,
    songById: (id: string) => Song | undefined) {
    this.getSongs = getSongs;
    this.isBlocklisted = isBlocklisted;
    this.songById = songById;
  }

  resolve(snapshot: ContinuationSnapshot): Song | undefined {
    return this.resolveIn(snapshot, this.getSongs());
  }

  /** 在指定候选列表中匹配；用于本地曲库未命中时回退到云端候选。 */
  resolveIn(snapshot: ContinuationSnapshot, songs: Song[]): Song | undefined {
    const byHash: Song | undefined = this.findByHash(snapshot, songs);
    if (byHash !== undefined && !this.isBlocklisted(byHash.id)) {
      return byHash;
    }
    const byId: Song | undefined = this.songById(snapshot.songId);
    if (byId !== undefined && !this.isBlocklisted(byId.id)) {
      return byId;
    }
    // 版本兼容：旧快照/旧歌曲来源可能仍带 webdav://，比较前统一规范化为 remote://；后续删除兼容。
    const sourceKey: string = MusicFolderService.dedupKey(
      canonicalRemoteSourceValue(snapshot.sourcePath));
    if (sourceKey.length > 0) {
      for (let i = 0; i < songs.length; i++) {
        const song: Song = songs[i];
        if (!this.isBlocklisted(song.id) &&
          MusicFolderService.dedupKey(canonicalRemoteSourceValue(song.sourcePath)) === sourceKey) {
          return song;
        }
      }
    }
    if (snapshot.title.length > 0) {
      const titleKey: string = this.normalizedTitleKey(snapshot.title);
      for (let i = 0; i < songs.length; i++) {
        const song: Song = songs[i];
        if (this.isBlocklisted(song.id)) {
          continue;
        }
        if (Math.abs(song.durationMs - snapshot.durationMs) > CONTINUE_MATCH_DURATION_TOLERANCE_MS) {
          continue;
        }
        if (song.title === snapshot.title ||
          (titleKey.length > 0 && this.normalizedTitleKey(song.title) === titleKey)) {
          return song;
        }
      }
    }
    if (snapshot.size > 0) {
      let candidate: Song | undefined = undefined;
      let count: number = 0;
      for (let i = 0; i < songs.length; i++) {
        const song: Song = songs[i];
        if (this.isBlocklisted(song.id) || song.size !== snapshot.size) {
          continue;
        }
        if (Math.abs(song.durationMs - snapshot.durationMs) > CONTINUE_MATCH_DURATION_TOLERANCE_MS) {
          continue;
        }
        count++;
        if (candidate === undefined) {
          candidate = song;
        } else if (snapshot.title.length > 0 &&
          this.normalizedTitleKey(song.title) === this.normalizedTitleKey(snapshot.title)) {
          candidate = song;
        }
      }
      if (candidate !== undefined && count === 1) {
        return candidate;
      }
      if (candidate !== undefined && snapshot.title.length > 0 &&
        this.normalizedTitleKey(candidate.title) === this.normalizedTitleKey(snapshot.title)) {
        return candidate;
      }
    }
    return undefined;
  }

  private findByHash(snapshot: ContinuationSnapshot, songs: Song[]): Song | undefined {
    if (snapshot.contentHash.length === 0) {
      return undefined;
    }
    const titleKey: string = snapshot.title.length > 0
      ? this.normalizedTitleKey(snapshot.title) : '';
    let candidate: Song | undefined = undefined;
    for (let i = 0; i < songs.length; i++) {
      const song: Song = songs[i];
      if (this.isBlocklisted(song.id) || song.contentHash !== snapshot.contentHash) {
        continue;
      }
      if (candidate === undefined) {
        candidate = song;
      }
      if (titleKey.length > 0 && this.normalizedTitleKey(song.title) === titleKey) {
        return song;
      }
    }
    return candidate;
  }

  private normalizedTitleKey(title: string): string {
    const parts: string[] = title.toLowerCase().split(' - ');
    const tokens: string[] = [];
    for (let i = 0; i < parts.length; i++) {
      const token: string = parts[i].trim();
      if (token.length > 0) {
        tokens.push(token);
      }
    }
    tokens.sort();
    return tokens.join('|');
  }
}
