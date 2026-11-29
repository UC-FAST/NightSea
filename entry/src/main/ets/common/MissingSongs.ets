export function isMassMissing(removed: number, total: number,
  minCount: number, ratio: number): boolean {
  if (removed === total) {
    return true;
  }
  return removed >= minCount && removed / total >= ratio;
}
