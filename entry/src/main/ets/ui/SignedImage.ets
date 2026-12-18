import { MediaLinks } from '../data/MediaLinks';
import { errText } from '../data/Json';

/** 通过 POST 换取短期签名链接后再加载的图片；避免把长期凭证放进 URL。 */
@ComponentV2
export struct SignedImage {
  @Param path: string = '';
  /** 0 表示铺满父容器 100%×100%；大于 0 时使用固定正方形尺寸。 */
  @Param fixedSize: number = 0;
  @Param radius: number = 0;
  @Local url: string = '';

  aboutToAppear(): void {
    this.load();
  }

  @Monitor('path')
  onPathChanged(): void {
    this.load();
  }

  private load(): void {
    const path = this.path;
    this.url = '';
    if (path.length === 0) {
      return;
    }
    MediaLinks.imageUrl(path).then((url: string): void => {
      if (this.path === path) {
        this.url = url;
      }
    }).catch((err: Object): void => {
      console.error(`[media] 获取图片链接失败 ${path}: ${errText(err, '')}`);
    });
  }

  build() {
    if (this.fixedSize > 0) {
      Stack() {
        if (this.url.length > 0) {
          Image(this.url)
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
        if (this.url.length > 0) {
          Image(this.url)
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
