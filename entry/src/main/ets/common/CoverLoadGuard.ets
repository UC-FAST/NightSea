/** 封面加载的竞态保护：递增 token 丢弃过期结果，并记录已加载路径。 */
export class CoverLoadGuard {
  private token: number = 0;
  private loadedPath: string = '';

  begin(): number {
    this.token += 1;
    return this.token;
  }

  isCurrent(token: number): boolean {
    return token === this.token;
  }

  isLoaded(path: string): boolean {
    return path === this.loadedPath;
  }

  markLoaded(path: string): void {
    this.loadedPath = path;
  }

  reset(): void {
    this.loadedPath = '';
  }
}
