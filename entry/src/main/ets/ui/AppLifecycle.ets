import { Session } from '../data/Session';
import { MusicRepository } from '../data/MusicRepository';
import { ImageCache } from '../data/ImageCache';
import { clearColorCache } from '../data/ArtworkColor';
import { MediaLinks } from '../data/MediaLinks';
import { Player } from '../playback/PlayerEngine';
import { AppNav } from './AppNav';
import { AppRuntime } from './AppRuntime';
import { AppUI, BottomBar, PlayerOpen } from './AppState';
import { ProviderKind } from '../data/ProviderTypes';

/**
 * 应用内“重启”：先清掉旧页面树的运行时残留，再让入口壳销毁并重建页面。
 * 不是结束进程；用于切换协议与首次引导完成后进入主页。
 */
export function refreshApplication(): void {
  AppUI.keyboardHide();
  MusicRepository.reset();
  Player.resetPlayback();
  ImageCache.clearMemory();
  clearColorCache();
  MediaLinks.clearMemory();
  BottomBar.height = 0;
  PlayerOpen.pending = false;
  AppNav.resetForRefresh();
  AppRuntime.reload();
}

/** 切换协议并立即刷新页面树：旧协议页面、队列、缓存与导航栈全部丢弃。 */
export function switchProvider(kind: ProviderKind): void {
  Session.selectProvider(kind);
  refreshApplication();
}
