/** 等待指定毫秒，供网络请求限速与批量任务间隔使用。 */
export function delay(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void) => {
    setTimeout(() => {
      resolve();
    }, ms);
  });
}
