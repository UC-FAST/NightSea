/** '#' 分组始终排在字母之后；两边都不是 '#' 时返回 0。 */
export function hashLastOrder(a: string, b: string): number {
  if (a === '#') {
    return 1;
  }
  if (b === '#') {
    return -1;
  }
  return 0;
}
