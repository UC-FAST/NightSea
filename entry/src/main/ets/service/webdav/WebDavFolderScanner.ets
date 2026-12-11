import { BusinessError } from '@kit.BasicServicesKit';
import { isAudioPath, stripExtension } from '../../common/FolderPath';
import { Logger } from '../../common/Logger';
import { normalizeRemotePath } from '../../common/WebDavPath';
import { WebDavEntry } from '../../model/WebDavConnection';
import { WebDavClient } from './WebDavClient';

const MAX_DIRS: number = 500;
const MAX_FILES: number = 5000;

export class WebDavFolderScanItem {
  entry: WebDavEntry = new WebDavEntry();
  lrcEntry: WebDavEntry | undefined = undefined;
}

export class WebDavFolderScanResult {
  /** false 表示有目录读取失败/超限，不能据此删除本地歌曲。 */
  complete: boolean = false;
  items: WebDavFolderScanItem[] = [];
  error: string = '';
}

/** 递归扫描 WebDAV 目录，收集音频与同名 .lrc。 */
export class WebDavFolderScanner {
  static async scan(client: WebDavClient, rootPath: string): Promise<WebDavFolderScanResult> {
    const result: WebDavFolderScanResult = new WebDavFolderScanResult();
    result.complete = true;
    const queue: string[] = [normalizeRemotePath(rootPath)];
    let dirCount: number = 0;
    while (queue.length > 0) {
      if (dirCount >= MAX_DIRS) {
        result.complete = false;
        result.error = 'directory limit reached';
        break;
      }
      const dir: string = queue[0];
      queue.splice(0, 1);
      dirCount++;
      let entries: WebDavEntry[] = [];
      try {
        entries = await client.list(dir);
      } catch (err) {
        const error: BusinessError = err as BusinessError;
        result.complete = false;
        if (result.error.length === 0) {
          result.error = error.message.length > 0 ? error.message : 'list folder failed';
        }
        Logger.warn('WebDavSync', `scan list failed: ${dir} ${error.message}`);
        continue;
      }

      const lrcByName: Map<string, WebDavEntry> = new Map<string, WebDavEntry>();
      for (let i = 0; i < entries.length; i++) {
        const entry: WebDavEntry = entries[i];
        if (!entry.isDirectory && entry.name.toLowerCase().endsWith('.lrc')) {
          lrcByName.set(entry.name.toLowerCase(), entry);
        }
      }

      for (let i = 0; i < entries.length; i++) {
        const entry: WebDavEntry = entries[i];
        if (entry.isDirectory) {
          queue.push(normalizeRemotePath(entry.path));
          continue;
        }
        const lowerName: string = entry.name.toLowerCase();
        if (!isAudioPath(lowerName)) {
          continue;
        }
        if (result.items.length >= MAX_FILES) {
          result.complete = false;
          result.error = 'file limit reached';
          break;
        }
        const item: WebDavFolderScanItem = new WebDavFolderScanItem();
        item.entry = entry;
        const lrcName: string = `${stripExtension(lowerName)}.lrc`;
        item.lrcEntry = lrcByName.get(lrcName);
        result.items.push(item);
      }
      if (!result.complete && result.error === 'file limit reached') {
        break;
      }
    }
    return result;
  }
}
