import { Session } from '../../data/Session';
import { L10n } from '../../data/L10n';
import { ProviderDescriptor, ProviderKind } from '../../data/ProviderTypes';
import { ProviderRegistry } from '../../data/ProviderRegistry';
import { Theme, Typo } from '../Theme';
import {
  InkText, Kicker, Hairline, AppTopBar, InkButton,
} from '../Components';
import { InkGlyph } from '../Icons';
import { AppUI, TopBarState } from '../AppState';
import { AppNav } from '../AppNav';
import { SecondaryTitleBar } from '../TopBar';
import { switchProvider } from '../AppLifecycle';

/**
 * 服务协议（内置插件）选择页：这里只负责选择与切换，不展示任何协议变量。
 * 每个协议自己的设置入口登记在设置首页，页面内容由该协议自行提供。
 */
@ComponentV2
export struct ProtocolSettingsScreen {
  @Local bar: TopBarState = new TopBarState();
  @Local pendingKind: ProviderKind = Session.providerKind;

  private apply(): void {
    if (this.pendingKind === Session.providerKind) {
      return;
    }
    const descriptor = ProviderRegistry.find(this.pendingKind);
    if (descriptor === null) {
      AppUI.toast('请选择服务协议');
      return;
    }
    AppUI.keyboardHide();
    AppUI.toast(L10n.fmt('fmt_switching_to', [descriptor.label]));
    switchProvider(this.pendingKind);
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column({ space: 0 }) {
        Scroll() {
          Column({ space: 0 }) {
            Row().height(AppTopBar.contentTop())
            Row().height(12)
            Kicker({ text: '服务协议' })
            Row().height(8)
            InkText({
              text: L10n.fmt('fmt_current_using', [ProviderRegistry.label(Session.providerKind)]),
              style: Typo.bodyMedium,
              color: Theme.ink.inkSoft,
            })
            Row().height(6)
            InkText({
              text: '同一时间只能启用一个协议。切换并重新载入后会销毁当前页面、播放状态与缓存；协议自己的变量与选项在设置首页的专属入口中维护。',
              style: Typo.bodySmall,
              color: Theme.ink.inkMuted,
            })
            Row().height(18)

            ForEach(ProviderRegistry.all(), (descriptor: ProviderDescriptor) => {
              Column({ space: 0 }) {
                Row({ space: 0 }) {
                  Stack({ alignContent: Alignment.Center }) {
                    if (this.pendingKind === descriptor.kind) {
                      InkGlyph({ name: 'check', boxSize: 15, color: Theme.ink.onAccent })
                    }
                  }
                  .width(24)
                  .height(24)
                  .borderRadius(12)
                  .backgroundColor(this.pendingKind === descriptor.kind
                    ? Theme.ink.accent : Theme.ink.fill)

                  Row().width(14).height(1)
                  Column({ space: 0 }) {
                    Row({ space: 0 }) {
                      InkText({
                        text: descriptor.label,
                        style: Typo.titleMedium,
                        color: Theme.ink.ink,
                      })
                      if (descriptor.kind === Session.providerKind) {
                        Row().width(8).height(1)
                        InkText({
                          text: '当前使用',
                          style: Typo.labelSmall,
                          color: Theme.ink.accent,
                        })
                      }
                    }
                    .alignItems(VerticalAlign.Center)

                    if (descriptor.description.length > 0) {
                      Row().height(2)
                      InkText({
                        text: descriptor.description,
                        style: Typo.bodySmall,
                        color: Theme.ink.inkMuted,
                      })
                    }
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
                .padding({ top: 16, bottom: 16 })
                .onClick((): void => {
                  this.pendingKind = descriptor.kind;
                })
                Hairline()
              }
              .width('100%')
            }, (descriptor: ProviderDescriptor) => descriptor.kind)

            Row().height(8)
            InkText({
              text: '切换协议后，原来的协议配置与登录状态仍保存在它自己的命名空间中，切回时会恢复。',
              style: Typo.bodySmall,
              color: Theme.ink.inkMuted,
            })
            Row().height(24)
            InkButton({
              text: '应用并重新载入',
              onTap: (): void => this.apply(),
              isEnabled: this.pendingKind !== Session.providerKind,
            })
            Row().height(26 + AppNav.floatClearance)
          }
          .width('100%')
          .padding({ left: 22, right: 22 })
          .alignItems(HorizontalAlign.Start)
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .height('100%')

      SecondaryTitleBar({ title: '服务协议', bar: this.bar })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.ink.canvas)
  }
}
