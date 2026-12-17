import { Theme } from '../../common/Theme';

/** 二级页一次渲染所需的歌曲派生结果快照（排序/来源过滤/字母）。 */
export class DetailSongsSnapshot {
  songCount: number = 0;
  hasSongsNoSource: boolean = false;
  letters: string[] = [];
}

/** 二级页渲染所需的全部派生值与布局参数，由宿主每次 build 计算一次。 */
export class DetailViewData {
  songCount: number = 0;
  hasSongsNoSource: boolean = false;
  hasHiddenCloudSongs: boolean = false;
  letters: string[] = [];
  paddingRight: number = Theme.PAGE_PADDING;
  columnsTemplate: string = '1fr';
  coverSize: number = 160;
  rowsGap: number = 0;
  contentEndOffset: number = 0;
}
