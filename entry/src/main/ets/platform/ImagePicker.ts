// @ts-nocheck
// 选图：鸿蒙用系统相册，Android 走平台桥打开系统文件选择器（壳层已缩图并转 base64）。
import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { IS_ANDROID, requestAndroidImagePick, setPickedImageHandler } from './BridgeClient';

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

export function pickImage(): Promise<PickedImage | null> {
  return IS_ANDROID ? pickImageAndroid() : pickImageHarmony();
}

function pickImageAndroid(): Promise<PickedImage | null> {
  return new Promise<PickedImage | null>((resolve, reject) => {
    setPickedImageHandler((data: string, name: string, mime: string): void => {
      setPickedImageHandler(null);
      // 空 base64 代表用户在系统选择器里取消了。
      if (data.length === 0) {
        resolve(null);
        return;
      }
      try {
        const bytes = new util.Base64Helper().decodeSync(data);
        const buffer = new ArrayBuffer(bytes.length);
        new Uint8Array(buffer).set(bytes);
        resolve(new PickedImage(buffer, name.length > 0 ? name : 'avatar.jpg',
          mime.length > 0 ? mime : 'image/jpeg'));
      } catch (err) {
        reject(new Error('更换头像失败'));
      }
    });
    if (!requestAndroidImagePick()) {
      setPickedImageHandler(null);
      reject(new Error('更换头像失败'));
    }
  });
}

async function pickImageHarmony(): Promise<PickedImage | null> {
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
