import { MusicProvider } from './MusicProvider';
import { ProviderDescriptor, ProviderKind, PROVIDER_SUBSONIC } from './ProviderTypes';
import { JIANYIN_DESCRIPTOR, JianYinProvider } from './JianYinProvider';
import { SUBSONIC_DESCRIPTOR, SubsonicProvider } from './SubsonicProvider';
import { LOCAL_DESCRIPTOR, LocalMusicProvider } from './LocalProvider';

/**
 * 内置协议登记表：所有协议随 App 编译内置，不支持运行时增删或热加载。
 * 新增一个内置协议只需要新建独立模块并在这里登记，再把描述符加入列表；
 * 页面、会话与媒体层通过描述符和能力工作，不再按协议名写布局或分支。
 */
export class ProviderRegistry {
  private static readonly DESCRIPTORS: ProviderDescriptor[] = [
    JIANYIN_DESCRIPTOR,
    SUBSONIC_DESCRIPTOR,
    LOCAL_DESCRIPTOR,
  ];

  static all(): ProviderDescriptor[] {
    return ProviderRegistry.DESCRIPTORS;
  }

  static find(kind: ProviderKind): ProviderDescriptor | null {
    if (kind.length === 0) {
      return null;
    }
    for (const descriptor of ProviderRegistry.DESCRIPTORS) {
      if (descriptor.kind === kind) {
        return descriptor;
      }
    }
    return null;
  }

  static label(kind: ProviderKind): string {
    const descriptor = ProviderRegistry.find(kind);
    return descriptor !== null ? descriptor.label : kind;
  }

  static create(kind: ProviderKind): MusicProvider | null {
    if (kind === JIANYIN_DESCRIPTOR.kind) {
      return new JianYinProvider();
    }
    if (kind === PROVIDER_SUBSONIC) {
      return new SubsonicProvider();
    }
    if (kind === LOCAL_DESCRIPTOR.kind) {
      return new LocalMusicProvider();
    }
    return null;
  }
}
