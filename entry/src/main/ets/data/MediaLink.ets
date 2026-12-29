/** 协议解析出的媒体地址、建议缓存时长与缓存许可。 */
export class MediaLink {
  readonly url: string;
  readonly expiresInSec: number;
  /** 是否允许写入应用缓存；本地文件本身已在应用目录内时声明 false，避免重复存储。 */
  readonly cacheable: boolean;

  constructor(url: string, expiresInSec: number = 3600, cacheable: boolean = true) {
    this.url = url;
    this.expiresInSec = expiresInSec;
    this.cacheable = cacheable;
  }
}
