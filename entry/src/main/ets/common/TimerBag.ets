export class TimerBag {
  private timers: Set<number> = new Set<number>();

  schedule(task: () => void, delayMs: number): number {
    let id: number = -1;
    id = setTimeout(() => {
      this.timers.delete(id);
      task();
    }, delayMs);
    this.timers.add(id);
    return id;
  }

  dispose(): void {
    this.timers.forEach((id: number) => {
      clearTimeout(id);
    });
    this.timers.clear();
  }
}
