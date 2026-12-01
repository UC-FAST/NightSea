import { image } from '@kit.ImageKit';
import { fileIo } from '@kit.CoreFileKit';

/**
 * TaskPool 中解码封面：文件打开、ImageSource 创建与像素解码都在工作线程完成。
 * PixelMap 属于 Transferable（NativeBinding）对象，setTransferDetached 后可转移回宿主线程，
 * 避免跨线程拷贝像素，也避免手动转换像素格式导致红蓝通道错乱。
 */
@Concurrent
export async function decodeCoverTask(path: string,
  desiredSize: number): Promise<image.PixelMap | undefined> {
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
