import {
  ALPHABET_BAR_LEFT, ALPHABET_BAR_RIGHT, ALPHABET_BAR_WIDTH, INDEX_SLIDE_GAP
} from './LibraryConstants';

export function indexOffScreenOffset(onLeft: boolean): number {
  const inset: number = onLeft ? ALPHABET_BAR_LEFT : ALPHABET_BAR_RIGHT;
  const distance: number = ALPHABET_BAR_WIDTH + inset + INDEX_SLIDE_GAP;
  return onLeft ? -distance : distance;
}
