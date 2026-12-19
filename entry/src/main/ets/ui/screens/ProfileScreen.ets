import { Session, User, SavedLogin } from '../../data/Session';
import { L10n } from '../../data/L10n';
import { Theme, Typo, withAlpha } from '../Theme';
import {
  InkText, Kicker, Hairline, PageHeader, InkButton, TextAction, UnderlinedField,
  AppTopBar,
} from '../Components';
import { InkGlyph } from '../Icons';
import { AppUI, TopBarState } from '../AppState';
import { SecondaryTitleBar } from '../TopBar';
import { AppNav } from '../AppNav';
import { SignedImage } from '../SignedImage';
import { ProfileStatsViewModel, ProfileViewModel } from '../ScreenViewModels';
import { SettingRow } from './SettingsScreens';
import {
  PROVIDER_JIANYIN, providerLabel,
} from '../../data/ProviderTypes';

/** 第 4 页：只负责登录状态、账户入口、个人数据与设置入口。 */
@ComponentV2
export struct ProfileScreen {
  /** 统计视图模型由 MusicRoot 持有：切页签重建页面时不会重新请求。 */
  @Param vm: ProfileStatsViewModel = new ProfileStatsViewModel();
  @Local refreshing: boolean = false;

  aboutToAppear(): void {
    this.vm.ensureLoaded();
  }

  @Monitor('vm.state')
  onStatsChanged(): void {
    if (!this.vm.state.loading) {
      this.refreshing = false;
    }
  }

  private refresh(): void {
    this.refreshing = true;
    this.vm.reload();
  }

  private statValue(raw: number): string {
    if (this.vm.state.loading || raw < 0) {
      return '—';
    }
    return `${raw}`;
  }

  @Builder
  private statsPanel() {
    Column({ space: 0 }) {
      Row().height(24)
      Kicker({ text: '我的数据' })
      Row().height(8)
      Row({ space: 0 }) {
        StatItem({ value: this.statValue(this.vm.state.uploaded), label: '已上传歌曲' })
        Column().width(1).height(30).backgroundColor(Theme.ink.hairline)
        StatItem({ value: this.statValue(this.vm.state.playlists), label: '歌单' })
        Column().width(1).height(30).backgroundColor(Theme.ink.hairline)
        StatItem({ value: this.statValue(this.vm.state.playlistTracks), label: '歌单内歌曲' })
      }
      .width('100%')
      .padding({ top: 14, bottom: 14 })
      .borderRadius(18)
      .backgroundColor(Theme.ink.raised)
    }
    .width('100%')
  }

  build() {
    Column({ space: 0 }) {
      PageHeader({ title: '我的' })
      Refresh({ refreshing: this.refreshing }) {
        Scroll() {
          Column({ space: 0 }) {
            Row().height(8)
            if (Session.user === null) {
              if (Session.guestMode) {
                InkText({
                  text: L10n.fmt('fmt_guest_mode', [Session.baseUrl]),
                  style: Typo.bodySmall,
                  color: Theme.ink.inkMuted,
                  lines: 1,
                })
                  .width('100%')
                  .padding({ top: 4, bottom: 4 })
              }
              LoginEntryCard()
            } else {
              AccountCard({ user: Session.user as User })
              this.statsPanel()
            }

            Row().height(30)
            Kicker({ text: '设置' })
            Row().height(4)
            Hairline()
            SettingRow({
              icon: 'settings',
              title: '设置',
              subtitle: '网络、主题、开源协议与关于',
              onTap: (): void => AppNav.openSettings(),
            })
            Hairline()

            Row().height(26)
            InkText({
              text: L10n.fmt('fmt_service', [Session.baseUrl]),
              style: Typo.bodySmall,
              color: withAlpha(Theme.ink.inkMuted, 0.55),
              lines: 1,
            })
            Row().height(26 + AppNav.floatClearance)
          }
          .width('100%')
          .padding({ left: 22, right: 22 })
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .height('100%')
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
      }
      .onRefreshing(() => this.refresh())
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
  }
}

/** 未登录：整张卡片就是登录入口。 */
@ComponentV2
struct LoginEntryCard {
  build() {
    Row({ space: 0 }) {
      Stack({ alignContent: Alignment.Center }) {
        InkGlyph({ name: 'person', boxSize: 28, color: Theme.ink.inkMuted })
      }
      .width(58)
      .height(58)
      .borderRadius(29)
      .backgroundColor(Theme.ink.fill)

      Row().width(16).height(1)
      Column({ space: 0 }) {
        InkText({ text: '登录账户', style: Typo.headlineSmall, color: Theme.ink.ink })
        Row().height(5)
        InkText({
          text: '登录后同步歌单与收藏',
          style: Typo.bodySmall,
          color: Theme.ink.inkMuted,
        })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      InkGlyph({ name: 'chevronRight', boxSize: 20, color: Theme.ink.inkMuted })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding(16)
    .borderRadius(20)
    .backgroundColor(Theme.ink.raised)
    .onClick((): void => AppNav.openLogin())
  }
}

/** 已登录：顶部账户卡，点进账户详情（头像、昵称、密码、退出）。 */
@ComponentV2
struct AccountCard {
  @Param user: User = new User('', '', '', '', '');

  private roleLabel(): string {
    switch (this.user.role) {
      case 'root':
        return '超级管理员';
      case 'admin':
        return '管理员';
      default:
        return '普通用户';
    }
  }

  build() {
    Row({ space: 0 }) {
      if (this.user.avatarUrl.length > 0) {
        SignedImage({ path: this.user.avatarUrl, fixedSize: 66, radius: 33 })
      } else {
        Stack({ alignContent: Alignment.Center }) {
          InkGlyph({ name: 'person', boxSize: 30, color: Theme.ink.inkMuted })
        }
        .width(66)
        .height(66)
        .borderRadius(33)
        .backgroundColor(Theme.ink.fill)
      }
      Row().width(16).height(1)
      Column({ space: 0 }) {
        InkText({
          text: this.user.displayName,
          style: Typo.headlineSmall,
          color: Theme.ink.ink,
          lines: 1,
        })
        Row().height(3)
        InkText({ text: `@${this.user.username}`, style: Typo.bodySmall, color: Theme.ink.inkMuted })
        Row().height(4)
        InkText({
          text: this.roleLabel(),
          style: Typo.labelSmall,
          color: withAlpha(Theme.ink.accent, 0.8),
        })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      InkGlyph({ name: 'chevronRight', boxSize: 20, color: Theme.ink.inkMuted })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding(16)
    .borderRadius(20)
    .backgroundColor(Theme.ink.raised)
    .onClick((): void => AppNav.openAccount())
  }
}

@ComponentV2
struct StatItem {
  @Param value: string = '—';
  @Param label: string = '';

  build() {
    Column({ space: 0 }) {
      InkText({ text: this.value, style: Typo.headlineSmall, color: Theme.ink.ink })
      Row().height(2)
      InkText({ text: this.label, style: Typo.bodySmall, color: Theme.ink.inkMuted })
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Center)
  }
}

/** 登录 / 注册：服务器在设置里配置，这里只负责账号与密码。 */
@ComponentV2
export struct LoginScreen {
  @Local vm: ProfileViewModel = new ProfileViewModel();
  @Local registerMode: boolean = false;
  @Local account: string = '';
  @Local password: string = '';
  @Local nickname: string = '';
  @Local bar: TopBarState = new TopBarState();

  private submit(): void {
    AppUI.keyboardHide();
    const server = Session.baseUrl;
    if (server.length === 0) {
      AppUI.toast('请先在「设置 → 网络设置」中填写服务器地址');
      return;
    }
    if (this.registering()) {
      this.vm.register(server, this.account, this.password, this.nickname)
        .then((ok: boolean): void => {
          if (ok) {
            this.finishAuth();
          }
        });
    } else {
      this.vm.login(Session.providerKind, server, this.account, this.password)
        .then((ok: boolean): void => {
          if (ok) {
            this.finishAuth();
          }
        });
    }
  }

  private enterGuest(): void {
    AppUI.keyboardHide();
    const server = Session.baseUrl;
    if (server.length === 0) {
      AppUI.toast('请先在「设置 → 网络设置」中填写服务器地址');
      return;
    }
    this.registerMode = false;
    this.vm.guest(Session.providerKind, server).then((ok: boolean): void => {
      if (ok) {
        this.finishAuth();
      }
    });
  }

  /** 登录成功直接返回：根组件监听 Session.dataVersion，会统一重载主页数据，不需要重启 App。 */
  private finishAuth(): void {
    AppUI.keyboardHide();
    AppNav.pop();
  }

  private providerLogins(): SavedLogin[] {
    // 快捷填充只显示当前服务 + 当前服务器下的账号，避免点了却连到别的服务器。
    return Session.savedLogins.filter((saved: SavedLogin): boolean =>
      saved.kind === Session.providerKind && saved.baseUrl === Session.baseUrl);
  }

  /** 注册只属于 GuoBeng；从网络设置切到 Navidrome 后要立即退回登录态。 */
  private registering(): boolean {
    return this.registerMode && Session.providerKind === PROVIDER_JIANYIN;
  }

  private serverLabel(): string {
    const server = Session.baseUrl;
    return `${providerLabel(Session.providerKind)} · ${server.length > 0 ? server : '未设置服务器'}`;
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column({ space: 0 }) {
        Scroll() {
          Column({ space: 0 }) {
            Row().height(AppTopBar.contentTop())
            Row().height(8)
            InkText({
              text: this.registering() ? '创建账户' : '登录账户',
              style: Typo.displaySmall,
              color: Theme.ink.ink,
            })
            Row().height(8)
            InkText({
              text: this.registering() ? '注册后即可同步歌单与收藏。'
                : '服务器在「设置 → 网络设置」中维护，这里只负责登录。',
              style: Typo.bodyMedium,
              color: Theme.ink.inkMuted,
            })

            Row().height(24)
            Kicker({ text: '当前服务' })
            Row().height(6)
            Row({ space: 0 }) {
              InkGlyph({ name: 'server', boxSize: 16, color: Theme.ink.inkMuted })
              Row().width(9).height(1)
              InkText({
                text: this.serverLabel(),
                style: Typo.bodySmall,
                color: Theme.ink.inkSoft,
                lines: 1,
              })
                .layoutWeight(1)
              TextAction({
                text: '网络设置',
                onTap: (): void => AppNav.openNetworkSettings(),
                color: Theme.ink.accent,
                showIcon: false,
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (!this.registering() && this.providerLogins().length > 0) {
              Row().height(22)
              Kicker({ text: '快捷填充' })
              Row().height(12)
              Scroll() {
                Row({ space: 8 }) {
                  ForEach(this.providerLogins(), (saved: SavedLogin) => {
                    Row({ space: 0 }) {
                      InkGlyph({ name: 'person', boxSize: 14, color: Theme.ink.inkMuted })
                      Row().width(7).height(1)
                      InkText({
                        text: `${saved.nickname} · ${providerLabel(saved.kind)} · ${saved.host}`,
                        style: Typo.labelLarge,
                        color: Theme.ink.ink,
                        lines: 1,
                      })
                    }
                    .alignItems(VerticalAlign.Center)
                    .borderRadius(20)
                    .backgroundColor(Theme.ink.fill)
                    .padding({ left: 13, right: 13, top: 9, bottom: 9 })
                    .onClick((): void => {
                      this.account = saved.username;
                    })
                    .gesture(LongPressGesture({ repeat: false, duration: 500 })
                      .onAction((): void => {
                        Session.removeSavedLogin(saved.key);
                        AppUI.toast('已删除该登录记录');
                      }))
                  }, (saved: SavedLogin) => saved.key)
                }
                .alignItems(VerticalAlign.Center)
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .width('100%')
              .height(40)
            }

            Row().height(30)
            UnderlinedField({
              value: this.account,
              onValueChange: (v: string): void => {
                this.account = v;
              },
              label: this.registering() ? '用户名' : '账号',
              placeholder: this.registering() ? '设置一个用户名' : '你的账号',
              enterKey: EnterKeyType.Next,
            })
            if (this.registering()) {
              Row().height(18)
              UnderlinedField({
                value: this.nickname,
                onValueChange: (v: string): void => {
                  this.nickname = v;
                },
                label: '昵称',
                placeholder: '可留空',
                enterKey: EnterKeyType.Next,
              })
            }
            Row().height(18)
            UnderlinedField({
              value: this.password,
              onValueChange: (v: string): void => {
                this.password = v;
              },
              label: '密码',
              placeholder: '输入密码',
              isPassword: true,
              enterKey: EnterKeyType.Done,
              onImeAction: (): void => {
                if (this.account.length > 0 && this.password.length > 0) {
                  this.submit();
                }
              },
            })
            if (this.vm.state.error.length > 0) {
              Row().height(12)
              InkText({ text: this.vm.state.error, style: Typo.bodySmall, color: Theme.ink.danger })
            }
            Row().height(28)
            InkButton({
              text: this.registering() ? '注册并登录' : '登录',
              onTap: (): void => this.submit(),
              isEnabled: this.account.length > 0 && this.password.length > 0,
              loading: this.vm.state.loading,
            })
            Row().height(4)
            Row() {
              TextAction({
                text: '仅浏览（游客模式）',
                onTap: (): void => this.enterGuest(),
                color: Theme.ink.inkSoft,
              })
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)

            if (Session.providerKind === PROVIDER_JIANYIN) {
              Row().height(2)
              Row() {
                TextAction({
                  text: this.registering() ? '已有账号？返回登录' : '没有账号？创建一个',
                  onTap: (): void => {
                    this.registerMode = !this.registerMode;
                    this.vm.clearError();
                  },
                  color: Theme.ink.inkSoft,
                })
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
            }
            Row().height(30 + AppNav.floatClearance)
          }
          .width('100%')
          .padding({ left: 22, right: 22 })
          .alignItems(HorizontalAlign.Start)
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
      }
      .width('100%')
      .height('100%')

      SecondaryTitleBar({ title: '登录账户', bar: this.bar })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.ink.canvas)
  }
}
