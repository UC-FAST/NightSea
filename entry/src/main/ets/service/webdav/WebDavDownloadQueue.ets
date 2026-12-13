import { WebDavEntry } from '../../model/WebDavConnection';

/** 下载队列：按远端路径去重，支持批次结束后取走和取消时回插。 */
export class WebDavDownloadQueue {
  private entries: WebDavEntry[] = [];
  private queuedPaths: string[] = [];

  enqueue(entries: WebDavEntry[]): number {
    let added: number = 0;
    for (let i = 0; i < entries.length; i++) {
      const path: string = entries[i].path;
      if (this.queuedPaths.indexOf(path) >= 0) {
        continue;
      }
      this.entries.push(entries[i]);
      this.queuedPaths.push(path);
      added++;
    }
    return added;
  }

  prepend(entries: WebDavEntry[]): number {
    const accepted: WebDavEntry[] = [];
    const paths: string[] = [];
    for (let i = 0; i < entries.length; i++) {
      const path: string = entries[i].path;
      if (this.queuedPaths.indexOf(path) >= 0 || paths.indexOf(path) >= 0) {
        continue;
      }
      accepted.push(entries[i]);
      paths.push(path);
    }
    if (accepted.length === 0) {
      return 0;
    }
    this.entries = accepted.concat(this.entries);
    this.queuedPaths = paths.concat(this.queuedPaths);
    return accepted.length;
  }

  has(path: string): boolean {
    return this.queuedPaths.indexOf(path) >= 0;
  }

  take(): WebDavEntry[] {
    const batch: WebDavEntry[] = this.entries;
    this.entries = [];
    this.queuedPaths = [];
    return batch;
  }

  paths(): string[] {
    return this.queuedPaths.slice();
  }

  clear(): void {
    this.entries = [];
    this.queuedPaths = [];
  }
}
