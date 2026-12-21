/** 本地 nightsea.db 的 schema 版本。每次结构性变更 +1。 */
export const LOCAL_SCHEMA_VERSION: number = 11;

export enum SchemaAction {
  CURRENT = 0,
  MIGRATE = 1,
  DOWNGRADE = 2
}

export function schemaAction(stored: number, latest: number): SchemaAction {
  if (stored === latest) {
    return SchemaAction.CURRENT;
  }
  if (stored > latest) {
    return SchemaAction.DOWNGRADE;
  }
  return SchemaAction.MIGRATE;
}
