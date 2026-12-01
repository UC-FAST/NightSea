/** 列复制计划：INSERT INTO 的目标列与 SELECT 的来源表达式。 */
export class ColumnCopyPlan {
  targets: string[] = [];
  sources: string[] = [];
}

/** 列名与顺序完全一致才算匹配；云同步注册对列顺序敏感。 */
export function columnsMatch(actual: string[], expected: string[]): boolean {
  if (actual.length !== expected.length) {
    return false;
  }
  for (let i = 0; i < actual.length; i++) {
    if (actual[i] !== expected[i]) {
      return false;
    }
  }
  return true;
}

/**
 * 生成 INSERT 的目标列与来源表达式。
 * 旧表缺列时使用 defaults 中的 SQL 字面量；缺少主键则返回 undefined，调用方必须放弃重建。
 */
export function buildColumnCopyPlan(expected: string[], actual: string[], primaryKey: string,
  defaults: Map<string, string>): ColumnCopyPlan | undefined {
  if (actual.indexOf(primaryKey) < 0) {
    return undefined;
  }
  const plan: ColumnCopyPlan = new ColumnCopyPlan();
  for (let i = 0; i < expected.length; i++) {
    const column: string = expected[i];
    plan.targets.push(column);
    if (actual.indexOf(column) >= 0) {
      plan.sources.push(column);
    } else {
      const fallback: string | undefined = defaults.get(column);
      plan.sources.push(fallback !== undefined ? fallback : 'NULL');
    }
  }
  return plan;
}
