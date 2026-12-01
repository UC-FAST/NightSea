import { Theme } from '../../common/Theme';
import { LibraryView } from '../../common/library/LibraryTypes';
import {
  COLLECTION_MAX_COLUMNS, COLLECTION_MIN_COLUMNS, COLLECTION_MIN_ITEM_WIDTH, GRID_CARD_MIN_WIDTH,
  GRID_CARD_MIN_WIDTH_NARROW, GRID_GAP, GRID_MAX_COLUMNS, GRID_MIN_AVAILABLE_WIDTH, INDEX_BAR_RESERVED_WIDTH,
  SONG_ROW_INDEX_GAP
} from '../../common/library/LibraryConstants';

export interface GridMetricsHost {
  contentWidthVp: () => number;
  isWide: () => boolean;
  manageMode: () => boolean;
  hasIndexLetters: (mode: number) => boolean;
  detailPaddingRight: () => number;
}

export class GridMetrics {
  private host: GridMetricsHost = {
    contentWidthVp: (): number => 0,
    isWide: (): boolean => false,
    manageMode: (): boolean => false,
    hasIndexLetters: (mode: number): boolean => false,
    detailPaddingRight: (): number => Theme.PAGE_PADDING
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

  rightPadding(mode: number): number {
    return this.host.hasIndexLetters(mode) && !this.host.manageMode()
      ? INDEX_BAR_RESERVED_WIDTH : Theme.PAGE_PADDING;
  }

  private cardIndexGap(mode: number): number {
    return this.host.hasIndexLetters(mode) && !this.host.manageMode() ? SONG_ROW_INDEX_GAP : 0;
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

  gridColumns(): number {
    return this.columns(this.availableWidth(
      this.rightPadding(LibraryView.SONGS) + this.cardIndexGap(LibraryView.SONGS)));
  }

  gridCardWidth(): number {
    const available: number = this.availableWidth(
      this.rightPadding(LibraryView.SONGS) + this.cardIndexGap(LibraryView.SONGS));
    return this.cardWidth(available, this.columns(available));
  }

  collectionAvailableWidth(mode: number): number {
    return Math.max(GRID_MIN_AVAILABLE_WIDTH,
      this.host.contentWidthVp() - Theme.PAGE_PADDING - this.rightPadding(mode) - this.cardIndexGap(mode));
  }

  collectionColumnsCount(mode: number): number {
    return this.columns(this.collectionAvailableWidth(mode));
  }

  collectionCardWidth(mode: number): number {
    const available: number = this.collectionAvailableWidth(mode);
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

  detailAvailableWidth(): number {
    const detailPadding: number = Math.max(Theme.PAGE_PADDING, this.host.detailPaddingRight());
    const indexGap: number = detailPadding >= INDEX_BAR_RESERVED_WIDTH ? SONG_ROW_INDEX_GAP : 0;
    const width: number = this.host.contentWidthVp() - Theme.PAGE_PADDING - detailPadding - indexGap;
    return Math.max(GRID_MIN_AVAILABLE_WIDTH, width);
  }

  detailColumns(): number {
    return this.columns(this.detailAvailableWidth());
  }

  detailCardWidth(): number {
    const available: number = this.detailAvailableWidth();
    return this.cardWidth(available, this.columns(available));
  }
}
