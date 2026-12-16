/** 返回洗牌后的新数组（Fisher-Yates，从末尾向前），不修改入参；随机源可注入便于单测。 */
export function shuffledCopy<T>(items: T[], random: () => number): T[] {
  const order: T[] = items.slice();
  for (let i = order.length - 1; i > 0; i--) {
    const j: number = Math.floor(random() * (i + 1));
    const temp: T = order[i];
    order[i] = order[j];
    order[j] = temp;
  }
  return order;
}

/** 顺序敏感数组比较：引用相同直接返回 true。 */
export function sameArrayItems<T>(left: T[], right: T[]): boolean {
  if (left === right) {
    return true;
  }
  if (left.length !== right.length) {
    return false;
  }
  for (let i = 0; i < left.length; i++) {
    if (left[i] !== right[i]) {
      return false;
    }
  }
  return true;
}
