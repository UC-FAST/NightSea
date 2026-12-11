import { WebDavEntry } from './WebDavConnection';

/** WebDAV 浏览列表行：条目本身不可变，选中状态单独可观察。 */
@ObservedV2
export class WebDavBrowserItem {
  entry: WebDavEntry = new WebDavEntry();
  @Trace selected: boolean = false;

  constructor(entry: WebDavEntry) {
    this.entry = entry;
  }
}
