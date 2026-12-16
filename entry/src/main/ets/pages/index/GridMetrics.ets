import { Theme } from '../../common/Theme';
import {
  COLLECTION_MAX_COLUMNS, COLLECTION_MIN_COLUMNS, COLLECTION_MIN_ITEM_WIDTH, GRID_CARD_MIN_WIDTH,
  GRID_CARD_MIN_WIDTH_NARROW, GRID_GAP, GRID_MAX_COLUMNS, GRID_MIN_AVAILABLE_WIDTH, INDEX_BAR_RESERVED_WIDTH,
  SONG_ROW_INDEX_GAP
} from '../../common/library/LibraryConstants';

interface GridMetricsHost {
  contentWidthVp: () => number;
  isWide: () => boolean;
}

/** 根列表一次派生得到的布局值，避免 build 内重复计算字母与列数。 */
export class LibraryGridLayout {
  letters: string[] = [];
  paddingRight: number = Theme.PAGE_PADDING;
  columnsTemplate: string = '1fr';
  coverSize: number = 160;
  indexListGap: number = 0;
}

export class GridMetrics {
  private host: GridMetricsHost = {
    contentWidthVp: (): number => 0,
    isWide: (): boolean => false
  };

  bind(host: GridMetricsHost): void {
    this.host = host;
  }

  templateFor(columns: number): string {
    const parts: string[] = [];
    for (let i = 0; i < columns; i++) {
      parts.push('1fr');
    }
    return parts.join(' ');
  }

  rightPadding(hasIndex: boolean): number {
    return hasIndex ? INDEX_BAR_RESERVED_WIDTH : Theme.PAGE_PADDING;
  }

  private cardIndexGap(hasIndex: boolean): number {
    return hasIndex ? SONG_ROW_INDEX_GAP : 0;
  }

  availableWidth(rightPadding: number): number {
    const width: number = this.host.contentWidthVp();
    return Math.max(GRID_MIN_AVAILABLE_WIDTH, width - Theme.PAGE_PADDING - rightPadding);
  }

  minCardWidth(): number {
    return this.host.isWide() ? GRID_CARD_MIN_WIDTH : GRID_CARD_MIN_WIDTH_NARROW;
  }

  columns(availableWidth: number): number {
    const count: number = Math.floor((availableWidth + GRID_GAP) / (this.minCardWidth() + GRID_GAP));
    return Math.max(2, Math.min(GRID_MAX_COLUMNS, count));
  }

  cardWidth(availableWidth: number, columns: number): number {
    return (availableWidth - GRID_GAP * (columns - 1)) / columns;
  }

  gridColumns(hasIndex: boolean): number {
    return this.columns(this.availableWidth(
      this.rightPadding(hasIndex) + this.cardIndexGap(hasIndex)));
  }

  gridCardWidth(hasIndex: boolean): number {
    const available: number = this.availableWidth(
      this.rightPadding(hasIndex) + this.cardIndexGap(hasIndex));
    return this.cardWidth(available, this.columns(available));
  }

  collectionAvailableWidth(mode: number, hasIndex: boolean): number {
    return Math.max(GRID_MIN_AVAILABLE_WIDTH,
      this.host.contentWidthVp() - Theme.PAGE_PADDING - this.rightPadding(hasIndex) -
      this.cardIndexGap(hasIndex));
  }

  collectionColumnsCount(mode: number, hasIndex: boolean): number {
    return this.columns(this.collectionAvailableWidth(mode, hasIndex));
  }

  collectionCardWidth(mode: number, hasIndex: boolean): number {
    const available: number = this.collectionAvailableWidth(mode, hasIndex);
    return this.cardWidth(available, this.columns(available));
  }

  collectionColumns(): number {
    if (!this.host.isWide()) {
      return 1;
    }
    const width: number = this.host.contentWidthVp() - Theme.PAGE_PADDING * 2;
    const count: number = Math.floor(width / COLLECTION_MIN_ITEM_WIDTH);
    return Math.max(COLLECTION_MIN_COLUMNS, Math.min(COLLECTION_MAX_COLUMNS, count));
  }

  detailAvailableWidth(paddingRight: number): number {
    const detailPadding: number = Math.max(Theme.PAGE_PADDING, paddingRight);
    const indexGap: number = detailPadding >= INDEX_BAR_RESERVED_WIDTH ? SONG_ROW_INDEX_GAP : 0;
    const width: number = this.host.contentWidthVp() - Theme.PAGE_PADDING - detailPadding - indexGap;
    return Math.max(GRID_MIN_AVAILABLE_WIDTH, width);
  }

  detailColumns(paddingRight: number): number {
    return this.columns(this.detailAvailableWidth(paddingRight));
  }

  detailCardWidth(paddingRight: number): number {
    const available: number = this.detailAvailableWidth(paddingRight);
    return this.cardWidth(available, this.columns(available));
  }
}
