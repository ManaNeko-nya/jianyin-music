import { UIUtils } from '@kit.ArkUI';
import { Session } from '../../data/Session';
import { L10n } from '../../data/L10n';
import {
  ProviderDescriptor, ProviderKind,
} from '../../data/ProviderTypes';
import { ProviderRegistry } from '../../data/ProviderRegistry';
import { MusicRepository } from '../../data/MusicRepository';
import { errText } from '../../data/Json';
import { Theme, Typo } from '../Theme';
import {
  InkText, Hairline, InkButton, TextAction, AppTopBar,
} from '../Components';
import { BarIconButton } from '../BarChrome';
import { InkGlyph } from '../Icons';
import { Backs, AppUI } from '../AppState';
import { FormModel, SchemaForm } from '../ProviderForms';
import { refreshApplication } from '../AppLifecycle';

/** 隐私协议正文占位：等正式文本确定后替换这里即可。 */
const PRIVACY_PLACEHOLDER: string = '隐私协议内容待补充';

type OnboardingStage = 'protocol' | 'setup' | 'login' | 'privacy';

/**
 * 首次启动引导：协议与变量 →（若协议声明支持登录）登录/游客 → 隐私协议 → 进入应用。
 * 三个页面一次性挂载在同一个 Stack 里，各自拥有独立的整页容器与滚动视口；
 * 切页只改 stage，非当前页的位移与透明度都由 stage 推导。
 */
@ComponentV2
export struct OnboardingScreen {
  @Local stage: OnboardingStage = 'protocol';
  @Local selectedKind: ProviderKind = '';
  @Local configModel: FormModel = new FormModel([]);
  @Local loginModel: FormModel = new FormModel([]);
  @Local registerModel: FormModel = new FormModel([]);
  @Local registerMode: boolean = false;
  @Local loading: boolean = false;
  @Local error: string = '';
  @Local agreed: boolean = false;
  private backHandler: () => boolean = (): boolean => false;

  aboutToAppear(): void {
    this.backHandler = (): boolean => {
      if (this.stage !== 'protocol') {
        this.goBack();
        return true;
      }
      return false;
    };
    Backs.push(this.backHandler);
  }

  aboutToDisappear(): void {
    Backs.pop(this.backHandler);
  }

  private descriptors(): ProviderDescriptor[] {
    return ProviderRegistry.all();
  }

  private desc(): ProviderDescriptor {
    const found = ProviderRegistry.find(this.selectedKind);
    return found !== null ? found : ProviderRegistry.all()[0];
  }

  private stageIndex(stage: OnboardingStage): number {
    if (stage === 'protocol') {
      return 0;
    }
    if (stage === 'setup') {
      return 1;
    }
    if (stage === 'login') {
      return 2;
    }
    return 3;
  }

  /** 与主导航换页一致：未选中页以 12vp 偏移滑出并淡出，选中页回到原位淡入。 */
  private stepOpacity(stage: OnboardingStage): number {
    return this.stage === stage ? 1 : 0;
  }

  private stepTranslate(stage: OnboardingStage): number {
    if (this.stage === stage) {
      return 0;
    }
    return this.stageIndex(stage) < this.stageIndex(this.stage) ? -12 : 12;
  }

  private stepHitTest(stage: OnboardingStage): HitTestMode {
    return this.stage === stage ? HitTestMode.Default : HitTestMode.None;
  }

  private loadConfigFor(kind: ProviderKind): void {
    const descriptor = ProviderRegistry.find(kind);
    if (descriptor === null) {
      this.configModel = new FormModel([]);
      return;
    }
    const saved = new Map<string, string>();
    for (const field of descriptor.configFields) {
      saved.set(field.key, Session.getConfigValue(kind, field.key));
    }
    const model = new FormModel(descriptor.configFields);
    model.loadFrom(saved);
    this.configModel = model;
  }

  private chooseKind(kind: ProviderKind): void {
    if (this.selectedKind === kind) {
      return;
    }
    this.selectedKind = kind;
    this.error = '';
    this.loadConfigFor(kind);
  }

  private goTo(stage: OnboardingStage): void {
    if (stage === this.stage) {
      return;
    }
    this.error = '';
    // V2 状态异步标脏：先把目标页已准备好的表单/误差文本等布局同步落地，
    // 再启动页面切换动画，避免新页内部按钮随布局变化被一起补间（看起来从上方掉下来）。
    UIUtils.flushUIUpdates();
    this.getUIContext().animateTo({ duration: 240, curve: Curve.FastOutSlowIn }, (): void => {
      this.stage = stage;
    });
  }

  private goBack(): void {
    if (this.stage === 'protocol') {
      return;
    }
    if (this.stage === 'login' && this.registerMode) {
      this.error = '';
      this.registerMode = false;
      return;
    }
    if (this.stage === 'privacy') {
      const descriptor = this.desc();
      if (descriptor.capabilities.login && !Session.loggedIn) {
        this.goTo('login');
      } else if (descriptor.configFields.length > 0) {
        this.goTo('setup');
      } else {
        this.goTo('protocol');
      }
      return;
    }
    if (this.stage === 'login') {
      this.goTo(this.desc().configFields.length > 0 ? 'setup' : 'protocol');
      return;
    }
    this.goTo('protocol');
  }

  private loadConfigModel(descriptor: ProviderDescriptor): void {
    const saved = new Map<string, string>();
    for (const field of descriptor.configFields) {
      saved.set(field.key, Session.getConfigValue(this.selectedKind, field.key));
    }
    const model = new FormModel(descriptor.configFields);
    model.loadFrom(saved);
    this.configModel = model;
  }

  /** 连接配置完成（或协议没有变量）后：正式选中协议并准备登录页，再决定下一阶段。 */
  private advanceAfterSetup(descriptor: ProviderDescriptor): void {
    Session.selectProvider(this.selectedKind);
    const login = new FormModel(descriptor.loginFields);
    let lastAccount = '';
    for (const saved of Session.savedLogins) {
      if (saved.kind === this.selectedKind && saved.baseUrl === Session.baseUrl) {
        lastAccount = saved.username;
      }
    }
    if (lastAccount.length > 0) {
      login.set('account', lastAccount);
    }
    const nextStage: OnboardingStage = descriptor.capabilities.login && !Session.loggedIn
      ? 'login' : 'privacy';
    this.error = '';
    this.loginModel = login;
    this.registerModel = new FormModel(descriptor.registerFields);
    this.registerMode = false;
    this.goTo(nextStage);
  }

  private nextFromProtocol(): void {
    const descriptor = ProviderRegistry.find(this.selectedKind);
    if (descriptor === null) {
      this.error = '请选择服务协议';
      return;
    }
    this.error = '';
    if (descriptor.configFields.length > 0) {
      this.loadConfigModel(descriptor);
      this.goTo('setup');
      return;
    }
    this.advanceAfterSetup(descriptor);
  }

  private nextFromSetup(): void {
    const descriptor = this.desc();
    const missing = this.configModel.missingLabel();
    if (missing.length > 0) {
      this.error = L10n.fmt('fmt_fill_field', [missing]);
      return;
    }
    for (const field of descriptor.configFields) {
      let value = this.configModel.value(field.key).trim();
      if (field.normalizeBase) {
        value = descriptor.normalizeBase(value);
      }
      if (field.required && value.length === 0) {
        this.error = L10n.fmt('fmt_fill_field', [field.label]);
        return;
      }
      Session.setConfigValue(this.selectedKind, field.key, value);
    }
    this.error = '';
    this.advanceAfterSetup(descriptor);
  }

  private submitLogin(): void {
    if (this.loading) {
      return;
    }
    const model = this.registerMode ? this.registerModel : this.loginModel;
    const missing = model.missingLabel();
    if (missing.length > 0) {
      this.error = L10n.fmt('fmt_fill_field', [missing]);
      return;
    }
    AppUI.keyboardHide();
    this.loading = true;
    this.error = '';
    if (this.registerMode) {
      MusicRepository.register(
        Session.baseUrl,
        this.registerModel.value('username'),
        this.registerModel.value('password'),
        this.registerModel.value('nickname'),
      ).then((): void => {
        this.loading = false;
        if (Session.loggedIn) {
          this.goTo('privacy');
        }
      }).catch((err: Object): void => {
        this.loading = false;
        this.error = errText(err, '注册失败');
      });
      return;
    }
    MusicRepository.login(
      Session.baseUrl,
      this.loginModel.value('account'),
      this.loginModel.value('password'),
    ).then((): void => {
      this.loading = false;
      if (Session.loggedIn) {
        this.goTo('privacy');
      }
    }).catch((err: Object): void => {
      this.loading = false;
      this.error = errText(err, '登录失败');
    });
  }

  private enterGuest(): void {
    if (this.loading) {
      return;
    }
    if (!this.desc().capabilities.guest) {
      return;
    }
    AppUI.keyboardHide();
    this.loading = true;
    this.error = '';
    MusicRepository.guest(Session.baseUrl).then((): void => {
      this.loading = false;
      this.goTo('privacy');
    }).catch((err: Object): void => {
      this.loading = false;
      this.error = errText(err, '游客模式连接失败');
    });
  }

  private finish(): void {
    if (!this.agreed || this.loading) {
      return;
    }
    Session.completeOnboarding();
    refreshApplication();
  }

  @Builder
  private errorBlock() {
    if (this.error.length > 0) {
      InkText({
        text: this.error,
        style: Typo.bodySmall,
        color: Theme.ink.danger,
      })
        .width('100%')
        .padding({ top: 4, bottom: 8 })
    }
  }

  @Builder
  private protocolPage() {
    Scroll() {
      Column({ space: 0 }) {
        InkText({ text: '选择服务协议', style: Typo.displaySmall, color: Theme.ink.ink })
        Row().height(8)
        InkText({
          text: '先选择要连接的服务类型；如果该协议声明了连接变量，下一步再填写。',
          style: Typo.bodyMedium,
          color: Theme.ink.inkMuted,
        })
        Row().height(22)
        ForEach(this.descriptors(), (descriptor: ProviderDescriptor) => {
          Column({ space: 0 }) {
            Row({ space: 0 }) {
              Stack({ alignContent: Alignment.Center }) {
                if (this.selectedKind === descriptor.kind) {
                  InkGlyph({ name: 'check', boxSize: 15, color: Theme.ink.onAccent })
                }
              }
              .width(24)
              .height(24)
              .borderRadius(12)
              .backgroundColor(this.selectedKind === descriptor.kind
                ? Theme.ink.accent : Theme.ink.fill)

              Row().width(14).height(1)
              Column({ space: 0 }) {
                InkText({
                  text: descriptor.label,
                  style: Typo.titleMedium,
                  color: Theme.ink.ink,
                })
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
            .onClick((): void => this.chooseKind(descriptor.kind))

            Hairline()
          }
          .width('100%')
        }, (descriptor: ProviderDescriptor) => descriptor.kind)

        this.errorBlock()
        Row().height(20)
        InkButton({
          text: '下一步',
          onTap: (): void => this.nextFromProtocol(),
          isEnabled: this.selectedKind.length > 0,
        })
        Row().height(36)
      }
      .width('100%')
      .padding({ left: 22, right: 22 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
  }

  @Builder
  private setupPage() {
    Scroll() {
      Column({ space: 0 }) {
        InkText({ text: '连接设置', style: Typo.displaySmall, color: Theme.ink.ink })
        Row().height(8)
        InkText({
          text: L10n.fmt('fmt_setup_config', [this.desc().label]),
          style: Typo.bodyMedium,
          color: Theme.ink.inkMuted,
        })
        Row().height(24)
        SchemaForm({
          model: this.configModel,
          onSubmit: (): void => this.nextFromSetup(),
        })
        this.errorBlock()
        Row().height(16)
        InkButton({
          text: '下一步',
          onTap: (): void => this.nextFromSetup(),
        })
        Row().height(36)
      }
      .width('100%')
      .padding({ left: 22, right: 22 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
  }

  @Builder
  private loginPage() {
    Scroll() {
      Column({ space: 0 }) {
        InkText({
          text: this.registerMode ? '创建账户' : '登录账户',
          style: Typo.displaySmall,
          color: Theme.ink.ink,
        })
        Row().height(8)
        InkText({
          text: this.registerMode ? '注册后即可同步歌单与收藏。' : '登录后即可同步你的歌单与收藏。',
          style: Typo.bodyMedium,
          color: Theme.ink.inkMuted,
        })
        Row().height(22)
        if (this.registerMode) {
          SchemaForm({
            model: this.registerModel,
            onSubmit: (): void => this.submitLogin(),
          })
        } else {
          SchemaForm({
            model: this.loginModel,
            onSubmit: (): void => this.submitLogin(),
          })
        }
        this.errorBlock()
        Row().height(10)
        InkButton({
          text: this.registerMode ? '注册并登录' : '登录',
          onTap: (): void => this.submitLogin(),
          isEnabled: !this.loading,
          loading: this.loading,
        })
        if (this.desc().capabilities.guest) {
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
        }
        if (this.desc().capabilities.register) {
          Row().height(2)
          Row() {
            TextAction({
              text: this.registerMode ? '已有账号？返回登录' : '没有账号？创建一个',
              onTap: (): void => {
                this.error = '';
                this.registerMode = !this.registerMode;
              },
              color: Theme.ink.inkSoft,
            })
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)
        }
        Row().height(36)
      }
      .width('100%')
      .padding({ left: 22, right: 22 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
  }

  @Builder
  private privacyPage() {
    Scroll() {
      Column({ space: 0 }) {
        InkText({ text: '隐私协议', style: Typo.displaySmall, color: Theme.ink.ink })
        Row().height(8)
        InkText({
          text: '请阅读并同意以下协议后进入应用。',
          style: Typo.bodyMedium,
          color: Theme.ink.inkMuted,
        })
        Row().height(20)
        Scroll() {
          Column({ space: 0 }) {
            InkText({
              text: PRIVACY_PLACEHOLDER,
              style: Typo.bodyMedium,
              color: Theme.ink.inkSoft,
            })
              .width('100%')
          }
          .width('100%')
          .padding(16)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .constraintSize({ maxHeight: 240 })
        .borderRadius(16)
        .backgroundColor(Theme.ink.raised)
        .scrollBar(BarState.Off)

        Row().height(20)
        Row({ space: 0 }) {
          Stack({ alignContent: Alignment.Center }) {
            if (this.agreed) {
              InkGlyph({ name: 'check', boxSize: 15, color: Theme.ink.onAccent })
            }
          }
          .width(24)
          .height(24)
          .borderRadius(12)
          .backgroundColor(this.agreed ? Theme.ink.accent : Theme.ink.fill)

          Row().width(12).height(1)
          InkText({
            text: '我已阅读并同意《隐私协议》',
            style: Typo.bodyMedium,
            color: Theme.ink.ink,
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ top: 8, bottom: 8 })
        .onClick((): void => {
          this.agreed = !this.agreed;
        })

        Row().height(18)
        InkButton({
          text: '同意并进入',
          onTap: (): void => this.finish(),
          isEnabled: this.agreed,
        })
        Row().height(36)
      }
      .width('100%')
      .padding({ left: 22, right: 22 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column({ space: 0 }) {
        Row().height(AppTopBar.topPad)
        Row({ space: 0 }) {
          if (this.stage !== 'protocol') {
            BarIconButton({ name: 'back', onTap: (): void => this.goBack() })
          }
        }
        .width('100%')
        .height(AppTopBar.barHeight)
        .padding({ left: 8, right: 8 })
        .alignItems(VerticalAlign.Center)

        Stack({ alignContent: Alignment.TopStart }) {
          Column({ space: 0 }) {
            this.protocolPage()
          }
          .width('100%')
          .height('100%')
          .opacity(this.stepOpacity('protocol'))
          .translate({ x: this.stepTranslate('protocol') })
          .zIndex(this.stage === 'protocol' ? 1 : 0)
          .hitTestBehavior(this.stepHitTest('protocol'))

          Column({ space: 0 }) {
            this.setupPage()
          }
          .width('100%')
          .height('100%')
          .opacity(this.stepOpacity('setup'))
          .translate({ x: this.stepTranslate('setup') })
          .zIndex(this.stage === 'setup' ? 1 : 0)
          .hitTestBehavior(this.stepHitTest('setup'))

          Column({ space: 0 }) {
            this.loginPage()
          }
          .width('100%')
          .height('100%')
          .opacity(this.stepOpacity('login'))
          .translate({ x: this.stepTranslate('login') })
          .zIndex(this.stage === 'login' ? 1 : 0)
          .hitTestBehavior(this.stepHitTest('login'))

          Column({ space: 0 }) {
            this.privacyPage()
          }
          .width('100%')
          .height('100%')
          .opacity(this.stepOpacity('privacy'))
          .translate({ x: this.stepTranslate('privacy') })
          .zIndex(this.stage === 'privacy' ? 1 : 0)
          .hitTestBehavior(this.stepHitTest('privacy'))
        }
        .width('100%')
        .layoutWeight(1)
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.ink.canvas)
  }
}
