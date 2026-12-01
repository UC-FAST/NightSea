/**
 * 失效域枚举：所有 UI 可观察的领域版本号只能通过 PlayerViewModel.bumpRevision 自增。
 *
 * 新增失效信号时先在这里加域，再在 bumpRevision 的 switch 里加一行；
 * scripts/check-invalidation.mjs 会禁止任何绕过入口的直接写入。
 */
export enum RevisionDomain {
  LIBRARY = 0,
  PLAYLIST = 1,
  COVER = 3
}
