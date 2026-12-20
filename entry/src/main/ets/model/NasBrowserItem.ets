import { NasEntry } from './NasConnection';

/** NAS 浏览列表行包装；条目本身不可变。 */
export class NasBrowserItem {
  entry: NasEntry = new NasEntry();

  constructor(entry: NasEntry) {
    this.entry = entry;
  }
}
