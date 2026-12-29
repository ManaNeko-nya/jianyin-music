import { Session } from '../../data/Session';
import { Theme } from '../Theme';
import { AppTopBar } from '../Components';
import { TopBarState } from '../AppState';
import { SecondaryTitleBar } from '../TopBar';
import {
  ProviderSettingsEntry, providerSettingsFor,
} from '../ProviderSettings';

/**
 * 插件设置宿主页：标题与整页正文都由当前协议登记的入口提供，
 * 宿主只负责统一的顶栏并把剩余高度交给插件页面，不包含任何协议专属布局。
 */
@ComponentV2
export struct ProviderSettingsScreen {
  @Local bar: TopBarState = new TopBarState();
  private entry: ProviderSettingsEntry | null = providerSettingsFor(Session.providerKind);

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column({ space: 0 }) {
        Row().height(AppTopBar.contentTop())
        Column({ space: 0 }) {
          if (this.entry !== null) {
            this.entry.builder.builder()
          }
        }
        .width('100%')
        .layoutWeight(1)

        Column().width('100%').height(0)
      }
      .width('100%')
      .height('100%')

      if (this.entry !== null) {
        SecondaryTitleBar({ title: this.entry.title, bar: this.bar })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.ink.canvas)
  }
}
