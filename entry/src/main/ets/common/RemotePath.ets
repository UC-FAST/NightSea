/** 折叠重复斜杠、解析 . / ..，并补前导 /；根目录保持 /。 */
export function normalizeRemotePath(path: string): string {
  const raw: string = typeof path === 'string' ? path.trim().split('\\').join('/') : '';
  const parts: string[] = raw.split('/');
  const stack: string[] = [];
  for (let i = 0; i < parts.length; i++) {
    const part: string = parts[i];
    if (part.length === 0 || part === '.') {
      continue;
    }
    if (part === '..') {
      if (stack.length > 0) {
        stack.pop();
      }
      continue;
    }
    stack.push(part);
  }
  return stack.length === 0 ? '/' : `/${stack.join('/')}`;
}

/** WebDAV 连接根路径归一化：补前导 /、折叠重复 / 并去尾部 /（保持既有持久化语义）。 */
export function normalizeRemoteRootPath(raw: string): string {
  let path: string = raw.trim();
  if (path.length === 0) {
    return '/';
  }
  if (!path.startsWith('/')) {
    path = `/${path}`;
  }
  while (path.indexOf('//') >= 0) {
    path = path.split('//').join('/');
  }
  if (path.length > 1 && path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  return path;
}
