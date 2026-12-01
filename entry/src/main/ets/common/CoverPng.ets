import { fileIo } from '@kit.CoreFileKit';

const PNG_SIGNATURE_LENGTH: number = 8;
const PNG_IEND_LENGTH: number = 12;
const PNG_MIN_LENGTH: number = PNG_SIGNATURE_LENGTH + PNG_IEND_LENGTH;

/** PNG 文件签名：89 50 4E 47 0D 0A 1A 0A。 */
const PNG_SIGNATURE: number[] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
/** PNG 结束块：长度为 0 的 IEND 加固定 CRC。 */
const PNG_IEND: number[] = [0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82];

function matches(bytes: Uint8Array, expected: number[]): boolean {
  for (let i = 0; i < expected.length; i++) {
    if (bytes[i] !== expected[i]) {
      return false;
    }
  }
  return true;
}

/** 是否带 PNG 签名。 */
export function isPngBuffer(data: ArrayBuffer): boolean {
  if (data.byteLength < PNG_SIGNATURE_LENGTH) {
    return false;
  }
  return matches(new Uint8Array(data, 0, PNG_SIGNATURE_LENGTH), PNG_SIGNATURE);
}

/** PNG 是否完整：签名正确且以 IEND 尾块结束。截断文件会缺少 IEND。 */
export function isCompletePngBuffer(data: ArrayBuffer): boolean {
  if (data.byteLength < PNG_MIN_LENGTH || !isPngBuffer(data)) {
    return false;
  }
  const tail: Uint8Array = new Uint8Array(data, data.byteLength - PNG_IEND_LENGTH, PNG_IEND_LENGTH);
  return matches(tail, PNG_IEND);
}

/** 读取文件头尾校验 PNG；文件缺失、读取失败或截断均返回 false。 */
export function isCompletePngFile(path: string): boolean {
  if (path.length === 0) {
    return false;
  }
  let file: fileIo.File | undefined = undefined;
  try {
    const stat: fileIo.Stat = fileIo.statSync(path);
    if (stat.size < PNG_MIN_LENGTH) {
      return false;
    }
    file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
    const head: ArrayBuffer = new ArrayBuffer(PNG_SIGNATURE_LENGTH);
    if (fileIo.readSync(file.fd, head, { offset: 0, length: PNG_SIGNATURE_LENGTH }) !==
      PNG_SIGNATURE_LENGTH) {
      return false;
    }
    const tail: ArrayBuffer = new ArrayBuffer(PNG_IEND_LENGTH);
    if (fileIo.readSync(file.fd, tail,
      { offset: stat.size - PNG_IEND_LENGTH, length: PNG_IEND_LENGTH }) !== PNG_IEND_LENGTH) {
      return false;
    }
    return matches(new Uint8Array(head), PNG_SIGNATURE) && matches(new Uint8Array(tail), PNG_IEND);
  } catch (err) {
    return false;
  } finally {
    if (file !== undefined) {
      try {
        fileIo.closeSync(file);
      } catch (err) { // silent-ok: 关闭探测句柄失败不影响结果
      }
    }
  }
}
