import { Session } from '../../data/Session';
import {
  AppSettings, CoverColorMode, DNS_PRESETS, DnsPreset, IpPreference, LanguageMode, ThemeMode,
  coverColorModeDescription, coverColorModeLabel, ipPreferenceLabel,
  languageModeDescription, languageModeLabel, splitDnsServers,
  themeModeDescription, themeModeLabel,
} from '../../data/AppSettings';
import { AppDns } from '../../data/AppDns';
import { Theme, Typo } from '../Theme';
import {
  InkText, Kicker, Hairline, AppTopBar, InkButton, UnderlinedField,
} from '../Components';
import { InkGlyph, IconName } from '../Icons';
import { AppNav } from '../AppNav';
import { AppUI, TopBarState } from '../AppState';
import { SecondaryTitleBar } from '../TopBar';
import { L10n } from '../../data/L10n';
import {
  ProviderKind, PROVIDER_JIANYIN, PROVIDER_SUBSONIC,
} from '../../data/ProviderTypes';
import { AppModalSheet } from '../AppModalSheet';
import { MediaCache, CacheStats } from '../../data/MediaCache';
import { ImageCache } from '../../data/ImageCache';

/** 设置主入口：只做菜单，具体选项都在各自的二级页面。 */
@ComponentV2
export struct SettingsHomeScreen {
  @Local bar: TopBarState = new TopBarState();

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column({ space: 0 }) {
        Scroll() {
          Column({ space: 0 }) {
            Row().height(AppTopBar.contentTop())
            Row().height(12)
            Kicker({ text: '设置' })
            Row().height(4)
            Hairline()
            SettingRow({
              icon: 'server',
              title: '网络设置',
              subtitle: '服务类型、服务器地址、IP 协议与兜底 DNS',
              onTap: (): void => AppNav.openNetworkSettings(),
            })
            Hairline()
            SettingRow({
              icon: 'speed',
              title: '播放设置',
              subtitle: '播放页与小窗的封面取色',
              onTap: (): void => AppNav.openPlaybackSettings(),
            })
            Hairline()
            SettingRow({
              icon: 'darkMode',
              title: '主题设置',
              subtitle: '深浅色外观与界面语言',
              onTap: (): void => AppNav.openThemeSettings(),
            })
            Hairline()
            SettingRow({
              icon: 'delete',
              title: '缓存管理',
              subtitle: '已听过的歌曲与已加载过的封面缓存',
              onTap: (): void => AppNav.openCacheSettings(),
            })
            Hairline()
            SettingRow({
              icon: 'checklist',
              title: '开源协议',
              subtitle: '开源项目与许可信息',
              onTap: (): void => AppNav.openLicenses(),
            })
            Hairline()
            SettingRow({
              icon: 'info',
              title: '关于软件',
              subtitle: '版本与客户端信息',
              trailingVersion: '1.1.2',
              onTap: (): void => AppNav.openAbout(),
            })
            Hairline()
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

      SecondaryTitleBar({ title: '设置', bar: this.bar })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.ink.canvas)
  }
}

/** 网络设置：服务类型、服务器地址、IP 协议与兜底 DNS 都在这里维护。 */
@ComponentV2
export struct NetworkSettingsScreen {
  @Local bar: TopBarState = new TopBarState();
  @Local provider: ProviderKind = Session.providerKind;
  @Local server: string = Session.baseUrl;
  @Local ipPref: IpPreference = AppSettings.ipPreference;
  @Local dohEndpoint: string = AppSettings.dohEndpoint;
  @Local dnsServers: string = AppSettings.dnsServers.join(', ');

  @Builder
  private providerChip(label: string, kind: ProviderKind) {
    InkText({
      text: label,
      style: Typo.labelLarge,
      color: this.provider === kind ? Theme.ink.onAccent : Theme.ink.ink,
    })
      .padding({ left: 14, right: 14, top: 9, bottom: 9 })
      .borderRadius(20)
      .backgroundColor(this.provider === kind ? Theme.ink.accent : Theme.ink.fill)
      .onClick((): void => this.chooseProvider(kind))
  }

  @Builder
  private ipChip(pref: IpPreference) {
    InkText({
      text: ipPreferenceLabel(pref),
      style: Typo.labelLarge,
      color: this.ipPref === pref ? Theme.ink.onAccent : Theme.ink.ink,
    })
      .padding({ left: 14, right: 14, top: 9, bottom: 9 })
      .borderRadius(20)
      .backgroundColor(this.ipPref === pref ? Theme.ink.accent : Theme.ink.fill)
      .onClick((): void => {
        this.ipPref = pref;
      })
  }

  @Builder
  private dnsPresetChip(preset: DnsPreset) {
    InkText({
      text: preset.name,
      style: Typo.labelLarge,
      color: this.presetSelected(preset) ? Theme.ink.onAccent : Theme.ink.ink,
    })
      .padding({ left: 14, right: 14, top: 9, bottom: 9 })
      .borderRadius(20)
      .backgroundColor(this.presetSelected(preset) ? Theme.ink.accent : Theme.ink.fill)
      .onClick((): void => this.chooseDnsPreset(preset))
  }

  private chooseProvider(kind: ProviderKind): void {
    if (kind === this.provider) {
      return;
    }
    // 已登录（或还留着登录用户）时切服务会让当前令牌与用户信息错位，必须先退出登录。
    if (Session.loggedIn || Session.user !== null) {
      AppUI.toast('请先在账户页退出登录，再切换服务类型');
      return;
    }
    this.provider = kind;
    this.server = Session.baseUrlFor(kind);
  }

  private presetSelected(preset: DnsPreset): boolean {
    return this.dohEndpoint.trim() === preset.endpoint &&
      splitDnsServers(this.dnsServers).join(',') === preset.servers.join(',');
  }

  private chooseDnsPreset(preset: DnsPreset): void {
    this.dohEndpoint = preset.endpoint;
    this.dnsServers = preset.servers.join(', ');
  }

  private save(): void {
    const normalized = Session.normalizeBase(this.server, this.provider);
    if (normalized.length === 0) {
      AppUI.toast('请填写服务器地址');
      return;
    }
    AppUI.keyboardHide();
    Session.applyNetwork(this.provider, normalized);
    this.server = Session.baseUrlFor(this.provider);
    AppSettings.setIpPreference(this.ipPref);
    AppSettings.setDnsConfig(this.dohEndpoint, splitDnsServers(this.dnsServers));
    this.dohEndpoint = AppSettings.dohEndpoint;
    this.dnsServers = AppSettings.dnsServers.join(', ');
    AppDns.refresh();
    AppUI.toast('网络设置已保存');
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column({ space: 0 }) {
        Scroll() {
          Column({ space: 0 }) {
            Row().height(AppTopBar.contentTop())
            Row().height(12)
            Kicker({ text: '服务类型' })
            Row().height(10)
            Row({ space: 8 }) {
              this.providerChip('GuoBeng', PROVIDER_JIANYIN)
              this.providerChip('Navidrome', PROVIDER_SUBSONIC)
            }
            .width('100%')
            if (Session.loggedIn || Session.user !== null) {
              Row().height(8)
              InkText({
                text: '已登录状态下不能切换服务类型，修改服务器地址后需要重新登录。',
                style: Typo.bodySmall,
                color: Theme.ink.inkMuted,
              })
            }

            Row().height(26)
            UnderlinedField({
              value: this.server,
              onValueChange: (v: string): void => {
                this.server = v;
              },
              label: '服务器地址',
              placeholder: this.provider === PROVIDER_SUBSONIC
                ? 'http://your-server:4533' : 'http://your-server:8000',
              enterKey: EnterKeyType.Done,
              onImeAction: (): void => this.save(),
            })
            Row().height(6)
            InkText({
              text: this.provider === PROVIDER_SUBSONIC
                ? '填 Navidrome/Subsonic 的根地址，默认端口通常是 4533，不要带 /rest'
                : '真机填电脑的局域网 IP 和端口，例如 http://your-server:8000',
              style: Typo.bodySmall,
              color: Theme.ink.inkMuted,
            })

            Row().height(26)
            Kicker({ text: 'IP 协议' })
            Row().height(10)
            Row({ space: 8 }) {
              this.ipChip(IpPreference.Auto)
              this.ipChip(IpPreference.Ipv4)
              this.ipChip(IpPreference.Ipv6)
            }
            .width('100%')
            Row().height(6)
            InkText({
              text: '解析服务器域名时优先使用的地址族；「两者都要」会在设备有可用 IPv6 时优先使用 IPv6。',
              style: Typo.bodySmall,
              color: Theme.ink.inkMuted,
            })

            Row().height(26)
            Kicker({ text: '域名解析' })
            Row().height(10)
            Row({ space: 8 }) {
              ForEach(DNS_PRESETS, (preset: DnsPreset) => {
                this.dnsPresetChip(preset)
              }, (preset: DnsPreset) => preset.name)
            }
            .width('100%')
            Row().height(14)
            UnderlinedField({
              value: this.dohEndpoint,
              onValueChange: (v: string): void => {
                this.dohEndpoint = v;
              },
              label: 'DoH 地址',
              placeholder: 'https://dns.alidns.com/resolve',
              enterKey: EnterKeyType.Next,
            })
            Row().height(14)
            UnderlinedField({
              value: this.dnsServers,
              onValueChange: (v: string): void => {
                this.dnsServers = v;
              },
              label: '兜底 DNS 服务器',
              placeholder: '223.5.5.5, 223.6.6.6',
              enterKey: EnterKeyType.Done,
              onImeAction: (): void => this.save(),
            })
            Row().height(6)
            InkText({
              text: '系统 DNS 解析失败时，先用 DoH 地址查询服务器 IP，再通过这些 DNS 兜底访问；多个地址用逗号分隔。',
              style: Typo.bodySmall,
              color: Theme.ink.inkMuted,
            })

            Row().height(24)
            InkButton({
              text: '保存',
              onTap: (): void => this.save(),
              isEnabled: this.server.trim().length > 0,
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

      SecondaryTitleBar({ title: '网络设置', bar: this.bar })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.ink.canvas)
  }
}

/** 主题设置：深浅色外观与界面语言。 */
@ComponentV2
export struct ThemeSettingsScreen {
  @Local bar: TopBarState = new TopBarState();
  @Local showRestart: boolean = false;

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column({ space: 0 }) {
        Scroll() {
          Column({ space: 0 }) {
            Row().height(AppTopBar.contentTop())
            Row().height(12)
            Kicker({ text: '外观主题' })
            Row().height(4)
            Hairline()
            ForEach(ThemeModes.all(), (mode: ThemeMode) => {
              ChoiceRow({
                title: themeModeLabel(mode),
                subtitle: themeModeDescription(mode),
                selected: AppSettings.themeMode === mode,
                onTap: (): void => {
                  AppSettings.setThemeMode(mode);
                  Theme.refresh();
                },
              })
              Hairline()
            }, (mode: ThemeMode) => `theme-${mode}`)

            Row().height(26)
            Kicker({ text: '语言' })
            Row().height(4)
            Hairline()
            ForEach(LanguageModes.all(), (mode: LanguageMode) => {
              ChoiceRow({
                title: languageModeLabel(mode),
                subtitle: languageModeDescription(mode),
                selected: AppSettings.languageMode === mode,
                onTap: (): void => {
                  if (AppSettings.languageMode === mode) {
                    return;
                  }
                  AppSettings.setLanguageMode(mode);
                  this.showRestart = true;
                },
              })
              Hairline()
            }, (mode: LanguageMode) => `lang-${mode}`)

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

      SecondaryTitleBar({ title: '主题设置', bar: this.bar })

      if (this.showRestart) {
        RestartNoticeSheet({ onDismiss: (): void => {
          this.showRestart = false;
        } })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.ink.canvas)
  }
}

/** 播放设置：播放页与小窗的封面取色。 */
@ComponentV2
export struct PlaybackSettingsScreen {
  @Local bar: TopBarState = new TopBarState();

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column({ space: 0 }) {
        Scroll() {
          Column({ space: 0 }) {
            Row().height(AppTopBar.contentTop())
            Row().height(12)
            Kicker({ text: '封面取色' })
            Row().height(4)
            Hairline()
            ForEach(CoverColorModes.all(), (mode: CoverColorMode) => {
              ChoiceRow({
                title: coverColorModeLabel(mode),
                subtitle: coverColorModeDescription(mode),
                selected: AppSettings.coverColorMode === mode,
                onTap: (): void => {
                  AppSettings.setCoverColorMode(mode);
                },
              })
              Hairline()
            }, (mode: CoverColorMode) => `cover-${mode}`)
            Row().height(10)
            InkText({
              text: '取色结果同时用于播放页背景与迷你播放条；浅色封面会自动改用浅色底与深色文字。',
              style: Typo.bodySmall,
              color: Theme.ink.inkMuted,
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

      SecondaryTitleBar({ title: '播放设置', bar: this.bar })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.ink.canvas)
  }
}

@ComponentV2
struct ChoiceRow {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param selected: boolean = false;
  @Event onTap: () => void = () => {
  };

  build() {
    Row({ space: 0 }) {
      Column({ space: 0 }) {
        InkText({ text: this.title, style: Typo.titleMedium, color: Theme.ink.ink })
        if (this.subtitle.length > 0) {
          Row().height(2)
          InkText({
            text: this.subtitle,
            style: Typo.bodySmall,
            color: Theme.ink.inkMuted,
          })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Row().width(14).height(1)
      Stack({ alignContent: Alignment.Center }) {
        if (this.selected) {
          InkGlyph({ name: 'check', boxSize: 15, color: Theme.ink.onAccent })
        }
      }
      .width(24)
      .height(24)
      .borderRadius(12)
      .backgroundColor(this.selected ? Theme.ink.accent : Theme.ink.fill)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ top: 15, bottom: 15 })
    .onClick((): void => this.onTap())
  }
}

/** 开源协议：项目自身的许可与依赖的开源项目。 */
@ComponentV2
export struct LicensesScreen {
  @Local bar: TopBarState = new TopBarState();

  @Builder
  private projectLink(name: string, url: string, license: string) {
    Column({ space: 4 }) {
      Row({ space: 8 }) {
        InkText({ text: name, style: Typo.titleSmall, color: Theme.ink.ink, lines: 1 })
          .layoutWeight(1)
        if (license.length > 0) {
          InkText({ text: license, style: Typo.labelSmall, color: Theme.ink.inkMuted })
        }
        Hyperlink(url, L10n.tr('打开 GitHub'))
          .color(Theme.ink.accent)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      InkText({
        text: url,
        style: Typo.bodySmall,
        color: Theme.ink.inkMuted,
        lines: 1,
      })
        .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column({ space: 0 }) {
        Scroll() {
          Column({ space: 0 }) {
            Row().height(AppTopBar.contentTop())
            Row().height(12)
            Kicker({ text: '本项目' })
            Row().height(8)
            InkText({
              text: '简音客户端以 MIT 许可证开源，你可以自由使用、修改和分发，但需要保留版权声明与许可声明。',
              style: Typo.bodyMedium,
              color: Theme.ink.inkSoft,
            })

            Row().height(26)
            Kicker({ text: '版权声明' })
            Row().height(8)
            InkText({
              text: 'Copyright © 2026 简音 / JianYin contributors\n\n本软件及其源代码依据 MIT 许可证发布。任何分发、修改或再发布均须保留上述版权声明及本许可声明；软件按“原样”提供，不附带任何明示或暗示的担保。',
              style: Typo.bodyMedium,
              color: Theme.ink.inkSoft,
            })

            Row().height(26)
            Kicker({ text: '开源项目与引用' })
            Row().height(10)
            this.projectLink('简音客户端', 'https://github.com/ManaNeko-nya/jianyin-music', 'MIT')
            Row().height(14)
            this.projectLink('GuoBeng 后端', 'https://github.com/ManaNeko-nya/guobeng-music-backend', 'MIT')
            Row().height(14)
            this.projectLink('Navidrome', 'https://github.com/navidrome/navidrome', 'GPL-3.0')
            Row().height(14)
            this.projectLink('OpenHarmony / HarmonyOS SDK', 'https://gitee.com/openharmony', 'Apache-2.0')
            Row().height(14)
            this.projectLink('ArkUI-X 跨平台框架', 'https://gitee.com/arkui-x', 'Apache-2.0')
            Row().height(14)
            this.projectLink('Android Open Source Project', 'https://source.android.com', 'Apache-2.0')
            Row().height(14)
            this.projectLink('OpenSubsonic / Subsonic API', 'https://opensubsonic.netlify.app', '规范引用')
            Row().height(14)
            this.projectLink('Hypium 测试框架', 'https://gitee.com/openharmony/testfwk_arkxtest', 'Apache-2.0')
            Row().height(14)
            this.projectLink('Hamock 测试辅助库', 'https://gitee.com/openharmony/testfwk_arkxtest', 'Apache-2.0')

            Row().height(22)
            Kicker({ text: '第三方组件说明' })
            Row().height(8)
            InkText({
              text: '以上项目仅作为平台、协议或测试工具被引用，其著作权归各自作者所有，并分别适用其仓库中声明的开源许可证。Navidrome 与本项目无隶属关系；接入 Subsonic/OpenSubsonic 兼容服务端仅表示协议兼容，不代表对相关商标或作品的认领。',
              style: Typo.bodySmall,
              color: Theme.ink.inkMuted,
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

      SecondaryTitleBar({ title: '开源协议', bar: this.bar })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.ink.canvas)
  }
}

@ComponentV2
export struct AboutScreen {
  @Local bar: TopBarState = new TopBarState();

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column({ space: 0 }) {
        Scroll() {
          Column({ space: 0 }) {
            Row().height(AppTopBar.contentTop())
            Stack({ alignContent: Alignment.Center }) {
              Column()
                .width(96)
                .height(96)
                .borderRadius(48)
                .backgroundColor('#FF0C0D11')
              InkGlyph({ name: 'musicNote', boxSize: 44, color: '#FFF3F2EE' })
            }
            .width(96)
            .height(96)
            Row().height(20)
            InkText({ text: '简音', style: Typo.displaySmall, color: Theme.ink.ink })
            InkText({ text: '版本 1.1.2', style: Typo.bodyMedium, color: Theme.ink.inkMuted })
            Row().height(24)
            InkText({
              text: '使用体验更像常规流媒体的音乐前端APP',
              style: Typo.bodyMedium,
              color: Theme.ink.inkSoft,
            })
            Row().height(10)
            InkText({
              text: '简音希望把自托管音乐库的使用体验做得像日常流媒体一样顺手：打开就能看到封面、推荐、专辑和艺人，播放、队列、歌词、搜索、歌单都在熟悉的位置。界面克制、动画流畅、信息层级清楚；音乐数据留在自己的服务器上，不绑定云账号，也不锁定单一后端。GuoBeng 与 Navidrome/Subsonic 都可以接入，未开放登录的服务器也可以用游客模式直接浏览。',
              style: Typo.bodyMedium,
              color: Theme.ink.inkSoft,
            })
            Row().height(26)
            Hairline()
            Row().height(16)
            InkText({
              text: '开源许可见「设置 → 开源协议」。',
              style: Typo.bodySmall,
              color: Theme.ink.inkMuted,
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

      SecondaryTitleBar({ title: '关于软件', bar: this.bar })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.ink.canvas)
  }
}

/** 缓存管理：查看封面与歌曲磁盘缓存占用，并支持一键清理。 */
@ComponentV2
export struct CacheSettingsScreen {
  @Local bar: TopBarState = new TopBarState();
  @Local stats: CacheStats = { artworkCount: 0, artworkBytes: 0, audioCount: 0, audioBytes: 0 };
  @Local clearing: boolean = false;

  aboutToAppear(): void {
    this.refresh();
  }

  private refresh(): void {
    this.stats = MediaCache.stats();
  }

  private formatBytes(bytes: number): string {
    if (bytes < 1024) {
      return `${bytes} B`;
    }
    if (bytes < 1024 * 1024) {
      return `${(bytes / 1024).toFixed(1)} KB`;
    }
    return `${(bytes / 1024 / 1024).toFixed(1)} MB`;
  }

  private clearAll(): void {
    if (this.clearing) {
      return;
    }
    this.clearing = true;
    try {
      MediaCache.clear();
      ImageCache.clearMemory();
      this.refresh();
      AppUI.toast('缓存已清理');
    } catch (err) {
      AppUI.toast('清理缓存失败');
    }
    this.clearing = false;
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column({ space: 0 }) {
        Scroll() {
          Column({ space: 0 }) {
            Row().height(AppTopBar.contentTop())
            Row().height(12)
            Kicker({ text: '已听过的歌曲' })
            Row().height(6)
            Hairline()
            Row({ space: 0 }) {
              Column({ space: 4 }) {
                InkText({ text: '音频缓存', style: Typo.titleMedium, color: Theme.ink.ink })
                InkText({ text: `${this.stats.audioCount} 首 · ${this.formatBytes(this.stats.audioBytes)}`, style: Typo.bodySmall, color: Theme.ink.inkMuted })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')
            .padding({ top: 15, bottom: 15 })
            Hairline()
            Row().height(22)
            Kicker({ text: '已加载过的封面' })
            Row().height(6)
            Hairline()
            Row({ space: 0 }) {
              Column({ space: 4 }) {
                InkText({ text: '封面缓存', style: Typo.titleMedium, color: Theme.ink.ink })
                InkText({ text: `${this.stats.artworkCount} 张 · ${this.formatBytes(this.stats.artworkBytes)}`, style: Typo.bodySmall, color: Theme.ink.inkMuted })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')
            .padding({ top: 15, bottom: 15 })
            Hairline()
            Row().height(22)
            InkText({
              text: '播放过的歌曲与加载成功的封面会自动缓存在本机，下次播放或打开播放器时直接使用缓存，不再重复请求网络。清理后不会删除账号与设置。',
              style: Typo.bodySmall,
              color: Theme.ink.inkMuted,
            })
            Row().height(22)
            InkButton({
              text: '清理缓存',
              onTap: (): void => this.clearAll(),
              loading: this.clearing,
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

      SecondaryTitleBar({ title: '缓存管理', bar: this.bar })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.ink.canvas)
  }
}

/** ThemeMode 枚举数组（ForEach 需要）。 */
export class ThemeModes {
  static all(): ThemeMode[] {
    return [ThemeMode.System, ThemeMode.Light, ThemeMode.Dark];
  }
}

/** CoverColorMode 枚举数组。 */
export class CoverColorModes {
  static all(): CoverColorMode[] {
    return [CoverColorMode.Vivid, CoverColorMode.Average];
  }
}

/** LanguageMode 枚举数组。 */
export class LanguageModes {
  static all(): LanguageMode[] {
    return [LanguageMode.System, LanguageMode.Chinese, LanguageMode.English];
  }
}

@ComponentV2
export struct RestartNoticeSheet {
  @Event onDismiss: () => void = () => {
  };

  build() {
    AppModalSheet({
      onDismissRequest: () => this.onDismiss(),
      title: L10n.fmt('fmt_restart_required', []),
    }) {
      Column({ space: 0 }) {
        Hairline()
        Row().height(16)
        InkText({
          text: L10n.fmt('fmt_restart_body', []),
          style: Typo.bodyMedium,
          color: Theme.ink.inkSoft,
        })
        Row().height(20)
        InkButton({
          text: L10n.fmt('fmt_got_it', []),
          onTap: (): void => this.onDismiss(),
        })
        Row().height(12)
      }
      .width('100%')
      .padding({ left: 20, right: 20 })
    }
  }
}

@ComponentV2
export struct SettingRow {
  @Param icon: IconName = 'info';
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param trailingVersion: string = '';
  @Event onTap: () => void = () => {
  };

  build() {
    Row({ space: 0 }) {
      InkGlyph({ name: this.icon, boxSize: 19, color: Theme.ink.inkMuted })
      Row().width(13).height(1)
      Column({ space: 0 }) {
        InkText({ text: this.title, style: Typo.titleSmall, color: Theme.ink.ink })
        if (this.subtitle.length > 0) {
          Row().height(2)
          InkText({
            text: this.subtitle,
            style: Typo.bodySmall,
            color: Theme.ink.inkMuted,
            lines: 1,
          })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Row().width(12).height(1)
      if (this.trailingVersion.length > 0) {
        InkText({
          text: this.trailingVersion,
          style: Typo.labelMedium,
          color: Theme.ink.inkMuted,
        })
        Row().width(6).height(1)
      }
      InkGlyph({ name: 'chevronRight', boxSize: 18, color: Theme.ink.inkMuted })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ top: 14, bottom: 14 })
    .onClick(() => this.onTap())
  }
}
