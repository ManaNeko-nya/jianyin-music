/**
 * 全局导航单例（官方推荐结构）：
 * - 页签切换用 Tabs 组件（TabContent 自带状态保持）；
 * - 所有二级页面共用一个 NavPathStack，由 Navigation 统一管理返回；
 * - activeTab 只记录当前页签，用于底部 Dock 高亮。
 */

import { AppMetrics, AppUI } from './AppState';
import { Session } from '../data/Session';
import { ProviderRegistry } from '../data/ProviderRegistry';
import { ProviderKind } from '../data/ProviderTypes';

export type TabId = 'home' | 'library' | 'playlists' | 'profile';

/** 按当前协议能力生成可用页签（协议未声明歌单能力时不出现歌单页签）。 */
export function visibleTabOrder(kind: ProviderKind): TabId[] {
  const tabs: TabId[] = ['home', 'library'];
  const descriptor = ProviderRegistry.find(kind);
  if (descriptor === null || descriptor.capabilities.playlists) {
    tabs.push('playlists');
  }
  tabs.push('profile');
  return tabs;
}

@ObservedV2
export class AppNavStore {
  /** 当前页签。 */
  @Trace activeTab: TabId = 'home';
  /** 曲库页内子页签：0 歌曲 / 1 专辑。 */
  @Trace libraryTab: number = 0;
  /** 是否处于二级页面；驱动底栏与迷你播放条的布局。 */
  @Trace hasDetail: boolean = false;
  /** 唯一的导航栈，承载全部二级页面。 */
  mainStack: NavPathStack = new NavPathStack();

  get isRootRoute(): boolean {
    // NavPathStack 只保存 NavDestination，Navigation 根内容不在栈中。
    return !this.hasDetail;
  }

  /** 滚动内容底部需要为悬浮迷你播放条让出的高度（vp）。 */
  get floatClearance(): number {
    return AppMetrics.miniBar + (this.hasDetail ? AppMetrics.navBottom : 0);
  }

  private syncDetail(): void {
    this.hasDetail = this.mainStack.size() > 0;
  }

  get canPop(): boolean {
    return this.mainStack.size() > 0;
  }

  tabIndex(): number {
    const index = this.visibleTabs().indexOf(this.activeTab);
    return index >= 0 ? index : 0;
  }

  tabByIndex(index: number): TabId {
    const tabs = this.visibleTabs();
    return index >= 0 && index < tabs.length ? tabs[index] : 'home';
  }

  visibleTabs(): TabId[] {
    return visibleTabOrder(Session.providerKind);
  }

  /** 切换页签（参考项目主页切换：只改 activeTab，由 animateTo 驱动页面位移与透明度）；若正处二级页面先回到根。 */
  selectTab(tab: TabId): void {
    if (this.mainStack.size() > 0) {
      this.mainStack.clear();
    }
    this.syncDetail();
    const tabs = this.visibleTabs();
    const next = tabs.indexOf(tab) >= 0 ? tab : 'home';
    if (next === this.activeTab) {
      return;
    }
    AppUI.animate(240, Curve.FastOutSlowIn, (): void => {
      this.activeTab = next;
    });
  }

  selectTabByIndex(index: number): void {
    this.selectTab(this.tabByIndex(index));
  }

  pop(): void {
    if (this.mainStack.size() > 0) {
      this.mainStack.pop();
    }
    this.syncDetail();
  }

  /** 回到页签根页面，用于改密后退出登录这类需要跨层返回的场景。 */
  popToRoot(): void {
    if (this.mainStack.size() > 0) {
      this.mainStack.clear();
    }
    this.syncDetail();
  }

  private push(route: string): void {
    this.mainStack.pushPathByName(route, undefined);
    this.syncDetail();
  }

  openSearch(): void {
    this.push('search');
  }

  openAlbum(albumId: number): void {
    this.push(`album/${albumId}`);
  }

  openArtist(artistId: number): void {
    this.push(`artist/${artistId}`);
  }

  openPlaylist(playlistId: number): void {
    this.push(`playlist/${playlistId}`);
  }

  /** 首页「全部专辑」：回到曲库页签并切到专辑子页签。 */
  openAllAlbums(): void {
    this.selectTab('library');
    this.libraryTab = 1;
  }

  openAbout(): void {
    this.push('settings/about');
  }

  /** 设置主入口（网络、主题、开源协议、关于）。 */
  openSettings(): void {
    this.push('settings');
  }

  openNetworkSettings(): void {
    this.push('settings/network');
  }

  openProtocolSettings(): void {
    this.push('settings/protocol');
  }

  /** 当前协议在设置页登记的专属设置入口。 */
  openProviderSettings(): void {
    this.push('settings/provider');
  }

  openThemeSettings(): void {
    this.push('settings/theme');
  }

  openPlaybackSettings(): void {
    this.push('settings/playback');
  }

  openCacheSettings(): void {
    this.push('settings/cache');
  }

  openLicenses(): void {
    this.push('settings/licenses');
  }

  /** 「我的」页顶部账户卡片：账户资料与安全设置。 */
  openAccount(): void {
    this.push('account');
  }

  openPassword(): void {
    this.push('account/password');
  }

  /** 未登录时点「去登录」跳到我的页签。 */
  openProfileTab(): void {
    this.selectTab('profile');
  }

  /** 应用内刷新（切换协议/重载）：清空二级页面栈与页签，回到首页初始状态。 */
  resetForRefresh(): void {
    if (this.mainStack.size() > 0) {
      this.mainStack.clear();
    }
    this.activeTab = 'home';
    this.libraryTab = 0;
    this.hasDetail = false;
  }

  openLogin(): void {
    this.push('login');
  }
}

export const AppNav: AppNavStore = new AppNavStore();
