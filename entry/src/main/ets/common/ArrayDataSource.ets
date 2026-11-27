/** 轻量 LazyForEach 数据源：整表替换与可见项局部刷新。 */
export class ArrayDataSource<T> implements IDataSource {
  private items: T[] = [];
  private listeners: DataChangeListener[] = [];

  setItems(items: T[]): void {
    this.items = items;
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataReloaded();
    }
  }

  notifyRange(first: number, last: number): void {
    if (this.items.length === 0) {
      return;
    }
    const start: number = Math.max(0, first);
    const end: number = Math.min(this.items.length - 1, last);
    for (let i = 0; i < this.listeners.length; i++) {
      for (let index = start; index <= end; index++) {
        this.listeners[i].onDataChange(index);
      }
    }
  }

  reload(): void {
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataReloaded();
    }
  }

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): T {
    return this.items[index];
  }

  /** 返回当前数据源数组的只读视图，调用方不得修改。 */
  toArray(): T[] {
    return this.items;
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const index: number = this.listeners.indexOf(listener);
    if (index >= 0) {
      this.listeners.splice(index, 1);
    }
  }
}
