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

export function nextTagProbeSize(currentBytes: number, requiredBytes: number, maxBytes: number): number {
  const current: number = Number.isFinite(currentBytes) ? Math.max(0, Math.floor(currentBytes)) : 0;
  const maximum: number = Number.isFinite(maxBytes) ? Math.max(0, Math.floor(maxBytes)) : 0;
  if (maximum <= 0 || current >= maximum) {
    return 0;
  }
  const required: number = Number.isFinite(requiredBytes) ? Math.floor(requiredBytes) : 0;
  let next: number = required > current ? required : current * 2;
  if (current <= 0) {
    next = Math.max(1, required);
  }
  if (next <= current) {
    next = current + 1;
  }
  if (next > maximum) {
    next = maximum;
  }
  return next > current ? next : 0;
}
