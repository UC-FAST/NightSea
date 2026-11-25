/** 单次延迟任务：重复 schedule 会取消上一次，避免输入抖动触发多次重算。 */
export class Debouncer {
  private delayMs: number;
  private timer: number = -1;

  constructor(delayMs: number) {
    this.delayMs = delayMs;
  }

  schedule(task: () => void): void {
    this.cancel();
    this.timer = setTimeout(() => {
      this.timer = -1;
      task();
    }, this.delayMs);
  }

  cancel(): void {
    if (this.timer >= 0) {
      clearTimeout(this.timer);
      this.timer = -1;
    }
  }
}
