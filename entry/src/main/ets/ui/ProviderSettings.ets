import { Session } from '../data/Session';
import {
  ProviderKind, PROVIDER_JIANYIN, PROVIDER_SUBSONIC,
} from '../data/ProviderTypes';
import { ProviderRegistry } from '../data/ProviderRegistry';
import { PROVIDER_LOCAL } from '../data/LocalProvider';
import { refreshApplication } from './AppLifecycle';
import { AppUI } from './AppState';
import { L10n } from '../data/L10n';
import { FormModel, SchemaForm } from './ProviderForms';
import { InkButton, InkText, Kicker } from './Components';
import { Theme, Typo } from './Theme';
import { AppNav } from './AppNav';
import { LocalMusicSettingsScreen } from './LocalMusicSettings';

/** 插件（协议）在设置页登记的唯一定位：一个标题、一个图标与整个页面正文。 */
export class ProviderSettingsEntry {
  readonly title: string;
  readonly icon: string;
  readonly builder: WrappedBuilder<[]>;

  constructor(title: string, icon: string, builder: WrappedBuilder<[]>) {
    this.title = title;
    this.icon = icon;
    this.builder = builder;
  }
}

/** 通用变量编辑：按协议声明的 configFields 渲染表单并保存到该协议自己的命名空间。 */
@ComponentV2
export struct ProviderVariablesContent {
  @Param kind: ProviderKind = '';
  @Local model: FormModel = new FormModel([]);
  @Local fieldCount: number = 0;

  aboutToAppear(): void {
    this.loadModel();
  }

  private loadModel(): void {
    const descriptor = ProviderRegistry.find(this.kind);
    if (descriptor === null) {
      this.model = new FormModel([]);
      this.fieldCount = 0;
      return;
    }
    const saved = new Map<string, string>();
    for (const field of descriptor.configFields) {
      saved.set(field.key, Session.getConfigValue(this.kind, field.key));
    }
    const model = new FormModel(descriptor.configFields);
    model.loadFrom(saved);
    this.model = model;
    this.fieldCount = descriptor.configFields.length;
  }

  private save(): void {
    const descriptor = ProviderRegistry.find(this.kind);
    if (descriptor === null) {
      AppUI.toast('当前协议不存在');
      return;
    }
    const missing = this.model.missingLabel();
    if (missing.length > 0) {
      AppUI.toast(L10n.fmt('fmt_fill_field', [missing]));
      return;
    }
    let changed = false;
    for (const field of descriptor.configFields) {
      let value = this.model.value(field.key).trim();
      if (field.normalizeBase) {
        value = descriptor.normalizeBase(value);
      }
      if (field.required && value.length === 0) {
        AppUI.toast(L10n.fmt('fmt_fill_field', [field.label]));
        return;
      }
      if (Session.getConfigValue(this.kind, field.key) !== value) {
        changed = true;
      }
      Session.setConfigValue(this.kind, field.key, value);
    }
    AppUI.keyboardHide();
    if (!changed) {
      AppUI.toast('配置未变化');
      return;
    }
    AppUI.toast('配置已保存，正在重新载入');
    refreshApplication();
  }

  build() {
    Scroll() {
      Column({ space: 0 }) {
        Row().height(14)
        Kicker({ text: '连接变量' })
        Row().height(6)
        InkText({
          text: '以下变量由当前协议声明并只保存在它自己的配置中。',
          style: Typo.bodySmall,
          color: Theme.ink.inkMuted,
        })
        Row().height(18)
        if (this.fieldCount > 0) {
          SchemaForm({
            model: this.model,
            onSubmit: (): void => this.save(),
          })
        }
        Row().height(10)
        InkButton({
          text: '保存',
          onTap: (): void => this.save(),
        })
        Row().height(26 + AppNav.floatClearance)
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
}

@Builder
export function JianYinSettingsBuilder() {
  ProviderVariablesContent({ kind: PROVIDER_JIANYIN })
}

@Builder
export function SubsonicSettingsBuilder() {
  ProviderVariablesContent({ kind: PROVIDER_SUBSONIC })
}

@Builder
export function LocalSettingsBuilder() {
  LocalMusicSettingsScreen()
}

let SETTINGS_BUILT: boolean = false;
const SETTINGS_ENTRIES: Map<ProviderKind, ProviderSettingsEntry> = new Map();

function ensureSettingsEntries(): void {
  if (SETTINGS_BUILT) {
    return;
  }
  SETTINGS_BUILT = true;
  SETTINGS_ENTRIES.set(PROVIDER_JIANYIN,
    new ProviderSettingsEntry('GuoBeng 设置', 'server', wrapBuilder(JianYinSettingsBuilder)));
  SETTINGS_ENTRIES.set(PROVIDER_SUBSONIC,
    new ProviderSettingsEntry('Navidrome 设置', 'server', wrapBuilder(SubsonicSettingsBuilder)));
  SETTINGS_ENTRIES.set(PROVIDER_LOCAL,
    new ProviderSettingsEntry('本地音乐设置', 'library', wrapBuilder(LocalSettingsBuilder)));
}

/** 读取指定协议在设置页登记的入口；每个协议最多一个。 */
export function providerSettingsFor(kind: ProviderKind): ProviderSettingsEntry | null {
  ensureSettingsEntries();
  const entry = SETTINGS_ENTRIES.get(kind);
  return entry !== undefined ? entry : null;
}

export function providerSettingsTitle(kind: ProviderKind): string {
  const entry = providerSettingsFor(kind);
  return entry !== null ? entry.title : '服务协议';
}
