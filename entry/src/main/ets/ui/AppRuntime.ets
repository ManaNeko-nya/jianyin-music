/** 入口壳（Index）与应用内刷新流程之间的唯一通道。 */
export class AppRuntimeStore {
  private reloadListener: (() => void) | null = null;

  bindReloadListener(listener: (() => void) | null): void {
    this.reloadListener = listener;
  }

  /** 让入口壳销毁旧页面树并按当前会话重建（不是结束进程）。 */
  reload(): void {
    if (this.reloadListener !== null) {
      this.reloadListener();
    }
  }
}

export const AppRuntime: AppRuntimeStore = new AppRuntimeStore();
