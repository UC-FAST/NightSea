import { connection, socket } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';

const CONNECT_TIMEOUT_MS: number = 15000;

/** WebDAV PUT 专用 TCP/TLS 套接字：支持分块发送与 close() 真正断开底层连接。 */
export class WebDavPutSocket {
  private host: string;
  private port: number;
  private useTls: boolean;
  private allowSelfSigned: boolean;
  private tcp: socket.TCPSocket | undefined = undefined;
  private tls: socket.TLSSocket | undefined = undefined;
  private closed: boolean = false;

  constructor(host: string, port: number, useTls: boolean, allowSelfSigned: boolean) {
    this.host = host;
    this.port = port;
    this.useTls = useTls;
    this.allowSelfSigned = allowSelfSigned;
  }

  async connect(): Promise<void> {
    const address: socket.NetAddress = await this.resolveAddress();
    if (this.closed) {
      throw new Error('put socket closed before connect');
    }
    if (this.useTls) {
      await this.connectTls(address);
      return;
    }
    await this.connectTcp(address);
  }

  private async connectTcp(address: socket.NetAddress): Promise<void> {
    const tcp: socket.TCPSocket = socket.constructTCPSocketInstance();
    this.tcp = tcp;
    if (this.closed) {
      this.closeSocketResources();
      throw new Error('put socket closed before connect');
    }
    const options: socket.TCPConnectOptions = {
      address,
      timeout: CONNECT_TIMEOUT_MS
    };
    await tcp.connect(options);
    if (this.closed) {
      this.closeSocketResources();
      throw new Error('put socket closed during connect');
    }
  }

  private async connectTls(address: socket.NetAddress): Promise<void> {
    const tls: socket.TLSSocket = socket.constructTLSSocketInstance();
    this.tls = tls;
    const family: number = address.family !== undefined ? address.family : 1;
    const localAddress: socket.NetAddress = {
      address: family === 2 ? '::' : '0.0.0.0',
      family,
      port: 0
    };
    await tls.bind(localAddress);
    if (this.closed) {
      this.closeSocketResources();
      throw new Error('put socket closed before connect');
    }
    const secureOptions: socket.TLSSecureOptions = {};
    const options: socket.TLSConnectOptions = {
      address,
      secureOptions,
      skipRemoteValidation: this.allowSelfSigned,
      timeout: CONNECT_TIMEOUT_MS
    };
    await tls.connect(options);
    if (this.closed) {
      this.closeSocketResources();
      throw new Error('put socket closed during connect');
    }
  }

  private async resolveAddress(): Promise<socket.NetAddress> {
    const trimmed: string = this.host.trim();
    const host: string = trimmed.startsWith('[') && trimmed.endsWith(']')
      ? trimmed.substring(1, trimmed.length - 1)
      : trimmed;
    if (host.indexOf(':') >= 0) {
      const ipv6: socket.NetAddress = {
        address: host,
        family: 2,
        port: this.port
      };
      return ipv6;
    }
    if (WebDavPutSocket.isIpv4(host)) {
      const ipv4: socket.NetAddress = {
        address: host,
        family: 1,
        port: this.port
      };
      return ipv4;
    }
    const resolved: socket.NetAddress[] = await connection.getAddressesByName(host);
    if (resolved.length === 0) {
      throw new Error('dns resolve failed');
    }
    const first: socket.NetAddress = resolved[0];
    const address: socket.NetAddress = {
      address: first.address,
      family: first.family !== undefined ? first.family : 1,
      port: this.port
    };
    return address;
  }

  private static isIpv4(host: string): boolean {
    const parts: string[] = host.split('.');
    if (parts.length !== 4) {
      return false;
    }
    for (let i = 0; i < parts.length; i++) {
      const part: string = parts[i];
      if (part.length === 0) {
        return false;
      }
      const value: number = Number(part);
      if (!Number.isInteger(value) || value < 0 || value > 255) {
        return false;
      }
    }
    return true;
  }

  async sendText(text: string): Promise<void> {
    if (this.tls !== undefined) {
      await this.tls.send(text);
      return;
    }
    if (this.tcp !== undefined) {
      const options: socket.TCPSendOptions = { data: text, encoding: 'UTF-8' };
      await this.tcp.send(options);
      return;
    }
    throw new Error('put socket not connected');
  }

  async sendBinary(data: ArrayBuffer): Promise<void> {
    if (this.tls !== undefined) {
      await this.tls.send(data);
      return;
    }
    if (this.tcp !== undefined) {
      const options: socket.TCPSendOptions = { data };
      await this.tcp.send(options);
      return;
    }
    throw new Error('put socket not connected');
  }

  onMessage(callback: (message: ArrayBuffer) => void): void {
    if (this.tls !== undefined) {
      this.tls.on('message', (info: socket.SocketMessageInfo): void => {
        callback(info.message);
      });
      return;
    }
    if (this.tcp !== undefined) {
      this.tcp.on('message', (info: socket.SocketMessageInfo): void => {
        callback(info.message);
      });
    }
  }

  onError(callback: (error: BusinessError) => void): void {
    if (this.tls !== undefined) {
      this.tls.on('error', (error: BusinessError): void => {
        callback(error);
      });
      return;
    }
    if (this.tcp !== undefined) {
      this.tcp.on('error', (error: BusinessError): void => {
        callback(error);
      });
    }
  }

  onClose(callback: () => void): void {
    if (this.tls !== undefined) {
      this.tls.on('close', (): void => {
        callback();
      });
      return;
    }
    if (this.tcp !== undefined) {
      this.tcp.on('close', (): void => {
        callback();
      });
    }
  }

  close(): void {
    this.closed = true;
    this.closeSocketResources();
  }

  private closeSocketResources(): void {
    const tls: socket.TLSSocket | undefined = this.tls;
    const tcp: socket.TCPSocket | undefined = this.tcp;
    this.tls = undefined;
    this.tcp = undefined;
    if (tls !== undefined) {
      try {
        tls.close().catch((err: BusinessError): void => {
          Logger.warn('WebDav', `tls socket close failed: ${err.message}`);
        });
      } catch (err) {
        Logger.warn('WebDav', `tls socket close threw: ${(err as BusinessError).message}`);
      }
    }
    if (tcp !== undefined) {
      try {
        tcp.close().catch((err: BusinessError): void => {
          Logger.warn('WebDav', `tcp socket close failed: ${err.message}`);
        });
      } catch (err) {
        Logger.warn('WebDav', `tcp socket close threw: ${(err as BusinessError).message}`);
      }
    }
  }
}
