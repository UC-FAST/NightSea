export function collectNewBlocklistIds(currentIds: string[], candidates: string[]): string[] {
  const seen: Set<string> = new Set<string>(currentIds);
  const result: string[] = [];
  for (let i = 0; i < candidates.length; i++) {
    const id: string = candidates[i];
    if (id.length === 0 || seen.has(id)) {
      continue;
    }
    seen.add(id);
    result.push(id);
  }
  return result;
}
