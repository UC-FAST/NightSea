/** 曲库管理态选择模型：管理开关、选中 id 与快速判定集合。 */
@ObservedV2
export class LibrarySelection {
  @Trace manageMode: boolean = false;
  @Trace selectedIds: string[] = [];
  /** 必须是 @Trace：行组件在 build 中读取它，选中变化才能触发重渲染。 */
  @Trace selectedSet: Set<string> = new Set<string>();
  /** 选择变更计数：供根页面 key 比较，避免拼接所有选中 id。 */
  @Trace selectionRevision: number = 0;
  private onChanged: () => void;

  constructor(onChanged: () => void) {
    this.onChanged = onChanged;
  }

  replace(ids: string[]): void {
    this.selectedIds = ids;
    // 替换整个 Set 引用，保证 @Trace 通知与 Set 内容一致。
    this.selectedSet = new Set<string>(ids);
    this.selectionRevision++;
    this.onChanged();
  }

  isSelected(id: string): boolean {
    return this.selectedSet.has(id);
  }

  toggle(id: string): void {
    if (this.isSelected(id)) {
      this.replace(this.selectedIds.filter((value: string) => value !== id));
    } else {
      this.replace(this.selectedIds.concat([id]));
    }
  }

  containsAll(targets: string[]): boolean {
    if (targets.length === 0 || this.selectedIds.length !== targets.length) {
      return false;
    }
    for (let i = 0; i < targets.length; i++) {
      if (!this.selectedSet.has(targets[i])) {
        return false;
      }
    }
    return true;
  }

  enter(): void {
    this.manageMode = true;
    this.replace([]);
    this.onChanged();
  }

  exit(): void {
    this.manageMode = false;
    this.replace([]);
    this.onChanged();
  }

  clear(): void {
    this.replace([]);
  }
}
