import { WebDavEntry } from './WebDavConnection';

/** WebDAV 浏览列表行包装；条目本身不可变。 */
export class WebDavBrowserItem {
  entry: WebDavEntry = new WebDavEntry();

  constructor(entry: WebDavEntry) {
    this.entry = entry;
  }
}
