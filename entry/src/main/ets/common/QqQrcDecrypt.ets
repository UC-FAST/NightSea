/**
 * QQ 音乐加密 QRC/罗马音解密入口：定制 3DES 解密 + zlib 解压 + QRC XML 转标准 LRC。
 * zlib 使用系统 in-memory API，仅在运行环境调用（本地单测覆盖纯算法部分）。
 */
import { zlib } from '@kit.BasicServicesKit';
import { Logger } from './Logger';
import { decodeUtf8Bytes, hexToBytes, parseQqQrcRomaXml, qrcTripleDesDecryptBytes } from './QqQrcCodec';

const INFLATE_CHUNK_SIZE: number = 8192;
const MAX_INFLATE_ROUNDS: number = 64;

async function inflateZlibToText(compressed: Uint8Array): Promise<string> {
  if (compressed.length === 0) {
    return '';
  }
  const zip: zlib.Zip = zlib.createZipSync();
  const strm: zlib.ZStream = {};
  const output: Uint8Array[] = [];
  let totalOut: number = 0;
  try {
    await zip.inflateInit(strm);
    const inputBuffer: ArrayBuffer = new ArrayBuffer(compressed.length);
    const inputView: Uint8Array = new Uint8Array(inputBuffer);
    inputView.set(compressed);
    strm.nextIn = inputBuffer;
    strm.availableIn = compressed.length;
    for (let round = 0; round < MAX_INFLATE_ROUNDS; round++) {
      const outBuf: ArrayBuffer = new ArrayBuffer(INFLATE_CHUNK_SIZE);
      strm.nextOut = outBuf;
      strm.availableOut = INFLATE_CHUNK_SIZE;
      let status: zlib.ReturnStatus = zlib.ReturnStatus.OK;
      let failed: boolean = false;
      try {
        status = await zip.inflate(strm, zlib.CompressFlushMode.SYNC_FLUSH);
      } catch (err) {
        failed = true;
      }
      const inner: zlib.ZStream = await zip.getZStream();
      const availOut: number = inner.availableOut ?? 0;
      const availIn: number = inner.availableIn ?? 0;
      const produced: number = INFLATE_CHUNK_SIZE - availOut;
      if (produced > 0) {
        output.push(new Uint8Array(outBuf, 0, produced));
        totalOut += produced;
      }
      strm.availableIn = availIn;
      strm.availableOut = availOut;
      strm.nextIn = inner.nextIn;
      strm.nextOut = inner.nextOut;
      if (failed || status === zlib.ReturnStatus.STREAM_END) {
        break;
      }
      if (status !== zlib.ReturnStatus.OK) {
        break;
      }
      if (produced === 0) {
        break;
      }
      if (availOut !== 0 && availIn === 0) {
        break;
      }
    }
  } catch (err) {
    Logger.warn('Lyrics', 'qq qrc inflate failed');
  }
  try {
    await zip.inflateEnd(strm);
  } catch (err) {
    Logger.warn('Lyrics', 'qq qrc inflateEnd failed');
  }
  const merged: Uint8Array = new Uint8Array(totalOut);
  let offset: number = 0;
  for (const chunk of output) {
    merged.set(chunk, offset);
    offset += chunk.length;
  }
  return decodeUtf8Bytes(merged);
}

/** 解密 QQ 加密 roma 十六进制串并转换为标准 LRC；失败返回空串。 */
export async function decodeQqEncryptedRoma(hex: string): Promise<string> {
  const encrypted: Uint8Array | undefined = hexToBytes(hex);
  if (encrypted === undefined || encrypted.length === 0) {
    return '';
  }
  const decrypted: Uint8Array = qrcTripleDesDecryptBytes(encrypted);
  const xml: string = await inflateZlibToText(decrypted);
  if (xml.trim().length === 0) {
    return '';
  }
  return parseQqQrcRomaXml(xml);
}
