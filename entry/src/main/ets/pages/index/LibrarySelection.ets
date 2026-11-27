/** 曲库管理态选择模型：管理开关、选中 id 与快速判定集合。 */
@Observed
export class LibrarySelection {
  manageMode: boolean = false;
  selectedIds: string[] = [];
  private selectedSet: Set<string> = new Set<string>();
  private onChanged: () => void;

  constructor(onChanged: () => void) {
    this.onChanged = onChanged;
  }

  replace(ids: string[]): void {
    this.selectedIds = ids;
    this.selectedSet.clear();
    for (let i = 0; i < ids.length; i++) {
      this.selectedSet.add(ids[i]);
    }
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
