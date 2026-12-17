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
  indexListGap: number = SONG_ROW_INDEX_GAP;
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

  cardIndexGap(hasIndex: boolean): number {
    return hasIndex ? SONG_ROW_INDEX_GAP : 0;
  }

  availableWidth(hasIndex: boolean): number {
    const width: number = this.host.contentWidthVp();
    return Math.max(GRID_MIN_AVAILABLE_WIDTH,
      width - Theme.PAGE_PADDING - this.rightPadding(hasIndex) - this.cardIndexGap(hasIndex));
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
    return this.columns(this.availableWidth(hasIndex));
  }

  gridCardWidth(hasIndex: boolean): number {
    const available: number = this.availableWidth(hasIndex);
    return this.cardWidth(available, this.columns(available));
  }

  collectionAvailableWidth(hasIndex: boolean): number {
    return this.availableWidth(hasIndex);
  }

  collectionColumnsCount(hasIndex: boolean): number {
    return this.columns(this.collectionAvailableWidth(hasIndex));
  }

  collectionCardWidth(hasIndex: boolean): number {
    const available: number = this.collectionAvailableWidth(hasIndex);
    return this.cardWidth(available, this.columns(available));
  }

  collectionColumns(hasIndex: boolean): number {
    if (!this.host.isWide()) {
      return 1;
    }
    const width: number = this.availableWidth(hasIndex);
    const count: number = Math.floor(width / COLLECTION_MIN_ITEM_WIDTH);
    return Math.max(COLLECTION_MIN_COLUMNS, Math.min(COLLECTION_MAX_COLUMNS, count));
  }

  detailAvailableWidth(hasIndex: boolean): number {
    return this.availableWidth(hasIndex);
  }

  detailColumns(hasIndex: boolean): number {
    return this.columns(this.detailAvailableWidth(hasIndex));
  }

  detailCardWidth(hasIndex: boolean): number {
    const available: number = this.detailAvailableWidth(hasIndex);
    return this.cardWidth(available, this.columns(available));
  }
}
