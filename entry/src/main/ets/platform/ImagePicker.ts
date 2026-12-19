// @ts-nocheck
// 相册选图：只在用户点「更换头像」时才加载系统模块，避免影响不支持的平台启动。
import { fileIo as fs } from '@kit.CoreFileKit';

/** 头像上限；超过后压缩交给服务端不现实，直接提示用户换一张。 */
const MAX_AVATAR_BYTES: number = 10 * 1024 * 1024;

export class PickedImage {
  readonly data: ArrayBuffer;
  readonly fileName: string;
  readonly contentType: string;

  constructor(data: ArrayBuffer, fileName: string, contentType: string) {
    this.data = data;
    this.fileName = fileName;
    this.contentType = contentType;
  }
}

export async function pickImage(): Promise<PickedImage | null> {
  const module = await import('@ohos.file.photoAccessHelper');
  const helper = module.photoAccessHelper !== undefined ? module.photoAccessHelper : module.default;
  const picker = new helper.PhotoViewPicker();
  const options = new helper.PhotoSelectOptions();
  options.MIMEType = helper.PhotoViewMIMETypes.IMAGE_TYPE;
  options.maxSelectNumber = 1;
  const result = await picker.select(options);
  const uris = result.photoUris;
  if (uris === undefined || uris === null || uris.length === 0) {
    return null;
  }
  const uri = uris[0];
  const file = fs.openSync(uri, fs.OpenMode.READ_ONLY);
  try {
    const stat = fs.statSync(file.fd);
    if (stat.size <= 0) {
      throw new Error('无法读取图片');
    }
    if (stat.size > MAX_AVATAR_BYTES) {
      throw new Error('图片不能超过 10 MB');
    }
    const buffer = new ArrayBuffer(stat.size);
    fs.readSync(file.fd, buffer);
    return new PickedImage(buffer, fileNameOf(uri), contentTypeOf(uri));
  } finally {
    fs.closeSync(file);
  }
}

function fileNameOf(uri: string): string {
  const clean = uri.split('?')[0];
  const slash = clean.lastIndexOf('/');
  const name = slash >= 0 ? clean.substring(slash + 1) : clean;
  return name.length > 0 ? name : 'avatar.jpg';
}

function contentTypeOf(uri: string): string {
  const name = fileNameOf(uri).toLowerCase();
  if (name.endsWith('.png')) {
    return 'image/png';
  }
  if (name.endsWith('.webp')) {
    return 'image/webp';
  }
  if (name.endsWith('.gif')) {
    return 'image/gif';
  }
  if (name.endsWith('.bmp')) {
    return 'image/bmp';
  }
  if (name.endsWith('.heic') || name.endsWith('.heif')) {
    return 'image/heic';
  }
  return 'image/jpeg';
}
