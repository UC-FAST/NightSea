import { image } from '@kit.ImageKit';
import { fileIo } from '@kit.CoreFileKit';

/**
 * TaskPool 中解码封面：文件打开、PNG 完整性校验、ImageSource 创建与像素解码都在工作线程完成。
 * PixelMap 属于 Transferable（NativeBinding）对象，setTransferDetached 后可转移回宿主线程，
 * 避免跨线程拷贝像素，也避免手动转换像素格式导致红蓝通道错乱。
 */
@Concurrent
export async function decodeCoverTask(path: string,
  desiredSize: number, validatePng: boolean): Promise<image.PixelMap | undefined> {
  if (validatePng) {
    const signatureLength: number = 8;
    const iendLength: number = 12;
    const minLength: number = signatureLength + iendLength;
    const signature: number[] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
    const iend: number[] = [0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82];
    let probe: fileIo.File | undefined = undefined;
    try {
      const stat: fileIo.Stat = fileIo.statSync(path);
      if (stat.size < minLength) {
        return undefined;
      }
      probe = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
      const head: ArrayBuffer = new ArrayBuffer(signatureLength);
      if (fileIo.readSync(probe.fd, head,
        { offset: 0, length: signatureLength }) !== signatureLength) {
        return undefined;
      }
      const tail: ArrayBuffer = new ArrayBuffer(iendLength);
      if (fileIo.readSync(probe.fd, tail,
        { offset: stat.size - iendLength, length: iendLength }) !== iendLength) {
        return undefined;
      }
      const headBytes: Uint8Array = new Uint8Array(head);
      const tailBytes: Uint8Array = new Uint8Array(tail);
      for (let i = 0; i < signatureLength; i++) {
        if (headBytes[i] !== signature[i]) {
          return undefined;
        }
      }
      for (let i = 0; i < iendLength; i++) {
        if (tailBytes[i] !== iend[i]) {
          return undefined;
        }
      }
    } catch (err) {
      return undefined;
    } finally {
      if (probe !== undefined) {
        try {
          fileIo.closeSync(probe.fd);
        } catch (err) { // silent-ok: 工作线程关闭校验句柄失败不影响返回结果
        }
      }
    }
  }

  let file: fileIo.File | undefined = undefined;
  let source: image.ImageSource | undefined = undefined;
  let pixelMap: image.PixelMap | undefined = undefined;
  try {
    file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
    source = image.createImageSource(file.fd);
    const options: image.DecodingOptions = {
      desiredSize: { width: desiredSize, height: desiredSize }
    };
    pixelMap = await source.createPixelMap(options);
    const transferred: image.PixelMap = pixelMap;
    pixelMap.setTransferDetached(true);
    pixelMap = undefined;
    return transferred;
  } catch (err) {
    return undefined;
  } finally {
    if (pixelMap !== undefined) {
      try {
        await pixelMap.release();
      } catch (err) { // silent-ok: 工作线程释放 PixelMap 失败不影响返回结果
      }
    }
    if (source !== undefined) {
      try {
        await source.release();
      } catch (err) { // silent-ok: 工作线程释放图像源失败不影响返回结果
      }
    }
    if (file !== undefined) {
      try {
        fileIo.closeSync(file.fd);
      } catch (err) { // silent-ok: 工作线程关闭文件句柄失败不影响返回结果
      }
    }
  }
}
