import { MusicRoot } from '../ui/MusicRoot';
import { OnboardingScreen } from '../ui/screens/OnboardingScreen';
import { Theme } from '../ui/Theme';
import { Backs } from '../ui/AppState';
import { AppNav } from '../ui/AppNav';
import { AppRuntime } from '../ui/AppRuntime';
import { Session } from '../data/Session';

// 入口壳使用 V1 组件（@Entry 要求），内部全部为 V2 组件。
@Entry
@Component
struct Index {
  /** 应用内刷新计数：变化时用 ForEach key 销毁旧的页面树并重建。 */
  @State shellKey: number = 0;

  aboutToAppear(): void {
    AppRuntime.bindReloadListener((): void => {
      this.shellKey = this.shellKey + 1;
    });
  }

  aboutToDisappear(): void {
    AppRuntime.bindReloadListener(null);
  }

  build() {
    Stack() {
      ForEach([this.shellKey], (_key: number) => {
        if (Session.onboardingDone && Session.hasProvider()) {
          MusicRoot()
        } else {
          OnboardingScreen()
        }
      }, (key: number) => `shell-${key}`)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.ink.canvas)
  }

  onBackPress(): boolean {
    if (Backs.handle()) {
      return true;
    }
    if (AppNav.canPop) {
      AppNav.pop();
      return true;
    }
    return false;
  }
}
