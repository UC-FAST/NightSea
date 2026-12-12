export function rangeLength(start: number, end: number): number {
  if (start < 0 || end < start) {
    return 0;
  }
  return end - start + 1;
}

export function isRangeStatusAccepted(status: number, start: number): boolean {
  if (status === 206) {
    return true;
  }
  return status === 200 && start === 0;
}

export function exceedsRangeLimit(received: number, nextChunk: number, expected: number): boolean {
  if (expected <= 0) {
    return true;
  }
  return received + nextChunk > expected;
}
