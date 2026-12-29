import { image } from '@kit.ImageKit';
import { ImageCache } from '../data/ImageCache';
import { errText } from '../data/Json';

/** 通过 POST 换取短期签名链接、再由应用自己下载解码的图片；避免把长期凭证放进 URL。 */
@ComponentV2
export struct SignedImage {
  @Param path: string = '';
  /** 0 表示铺满父容器 100%×100%；大于 0 时使用固定正方形尺寸。 */
  @Param fixedSize: number = 0;
  @Param radius: number = 0;
  /** 组件声明是否允许缓存该封面；协议若声明禁止缓存，则无论此处为何值都不落盘。 */
  @Param cacheable: boolean = true;
  @Local pixelMap: image.PixelMap | null = null;

  aboutToAppear(): void {
    this.load();
  }

  @Monitor('path', 'cacheable')
  onSourceChanged(): void {
    this.load();
  }

  private load(): void {
    const path = this.path;
    const cacheable = this.cacheable;
    // 内存命中直接同步复用，避免组件重建/切页时先清空再等待异步回调导致封面闪烁。
    const hit = ImageCache.peekCover(path, cacheable);
    if (hit !== null) {
      this.pixelMap = hit;
      return;
    }
    this.pixelMap = null;
    if (path.length === 0) {
      return;
    }
    ImageCache.loadCover(path, cacheable).then((pixelMap: image.PixelMap | null): void => {
      if (this.path === path && this.cacheable === cacheable) {
        this.pixelMap = pixelMap;
      }
    }).catch((err: Object): void => {
      console.error(`[media] 获取图片失败 ${path}: ${errText(err, '')}`);
    });
  }

  build() {
    if (this.fixedSize > 0) {
      Stack() {
        if (this.pixelMap !== null) {
          Image(this.pixelMap as image.PixelMap)
            .objectFit(ImageFit.Cover)
            .draggable(false)
            .width('100%')
            .height('100%')
        }
      }
      .width(this.fixedSize)
      .height(this.fixedSize)
      .borderRadius(this.radius)
      .clip(true)
    } else {
      Stack() {
        if (this.pixelMap !== null) {
          Image(this.pixelMap as image.PixelMap)
            .objectFit(ImageFit.Cover)
            .draggable(false)
            .width('100%')
            .height('100%')
        }
      }
      .width('100%')
      .height('100%')
    }
  }
}
