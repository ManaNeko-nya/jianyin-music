import { Session, User } from '../../data/Session';
import { MusicRepository } from '../../data/MusicRepository';
import { errText } from '../../data/Json';
import { Theme, Typo, withAlpha } from '../Theme';
import {
  InkText, Hairline, InkButton, TextAction, UnderlinedField, AppTopBar,
} from '../Components';
import { InkGlyph } from '../Icons';
import { SignedImage } from '../SignedImage';
import { SecondaryTitleBar } from '../TopBar';
import { AppNav } from '../AppNav';
import { AppUI, TopBarState } from '../AppState';
import { AccountViewModel } from '../ScreenViewModels';
import { pickImage, PickedImage } from '../../platform/ImagePicker';
import { SettingRow } from './SettingsScreens';

/** 账户资料：头像、昵称与修改密码入口；从「我的」页顶部账户卡进入。 */
@ComponentV2
export struct AccountScreen {
  @Local vm: AccountViewModel = new AccountViewModel();
  @Local user: User | null = Session.user;
  @Local nickname: string = '';
  @Local avatarBusy: boolean = false;
  @Local bar: TopBarState = new TopBarState();

  aboutToAppear(): void {
    const current = Session.user;
    this.user = current;
    this.nickname = current !== null ? current.displayName : '';
  }

  private roleLabel(role: string): string {
    switch (role) {
      case 'root':
        return '超级管理员';
      case 'admin':
        return '管理员';
      default:
        return '普通用户';
    }
  }

  private saveNickname(): void {
    const trimmed = this.nickname.trim();
    const current = this.user;
    if (trimmed.length === 0) {
      AppUI.toast('昵称不能为空');
      return;
    }
    if (current !== null && trimmed === current.displayName) {
      return;
    }
    AppUI.keyboardHide();
    this.vm.saveNickname(trimmed).then((ok: boolean): void => {
      if (!ok) {
        return;
      }
      this.user = Session.user;
      AppUI.toast('昵称已更新');
    });
  }

  private chooseAvatar(): void {
    if (this.avatarBusy) {
      return;
    }
    this.avatarBusy = true;
    this.vm.clearError();
    pickImage().then((picked: PickedImage | null): void => {
      if (picked === null) {
        this.avatarBusy = false;
        return;
      }
      this.applyPickedAvatar(picked);
    }).catch((err: Object): void => {
      this.avatarBusy = false;
      const text = errText(err, '');
      // 用户取消选择不是错误，不弹提示。
      if (text.indexOf('cancel') < 0 && text.indexOf('取消') < 0) {
        AppUI.toast(errText(err, '更换头像失败'));
      }
    });
  }

  private applyPickedAvatar(picked: PickedImage): void {
    MusicRepository.uploadAvatar(picked.data, picked.fileName, picked.contentType)
      .then((url: string): Promise<boolean> => this.vm.saveAvatar(url))
      .then((ok: boolean): void => {
        this.avatarBusy = false;
        if (ok) {
          this.user = Session.user;
          AppUI.toast('头像已更新');
        }
      })
      .catch((err: Object): void => {
        this.avatarBusy = false;
        AppUI.toast(errText(err, '更换头像失败'));
      });
  }

  @Builder
  private avatarBlock() {
    Column({ space: 0 }) {
      Stack({ alignContent: Alignment.Center }) {
        if (this.user !== null && (this.user as User).avatarUrl.length > 0) {
          SignedImage({ path: (this.user as User).avatarUrl, fixedSize: 96, radius: 48 })
        } else {
          Stack({ alignContent: Alignment.Center }) {
            InkGlyph({ name: 'person', boxSize: 38, color: Theme.ink.inkMuted })
          }
          .width(96)
          .height(96)
          .borderRadius(48)
          .backgroundColor(Theme.ink.fill)
        }
      }
      .width(96)
      .height(96)

      if (MusicRepository.capabilities.avatarUpload) {
        Row().height(8)
        TextAction({
          text: this.avatarBusy ? '正在上传…' : '更换头像',
          onTap: (): void => this.chooseAvatar(),
          color: Theme.ink.accent,
          showIcon: false,
        })
      }

      if (this.user !== null) {
        Row().height(6)
        InkText({
          text: `${(this.user as User).displayName} · @${(this.user as User).username}`,
          style: Typo.bodyMedium,
          color: Theme.ink.inkMuted,
          lines: 1,
        })
        Row().height(2)
        InkText({
          text: this.roleLabel((this.user as User).role),
          style: Typo.labelSmall,
          color: withAlpha(Theme.ink.accent, 0.8),
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }

  /** 编辑项由当前协议声明的能力决定；不支持编辑时只展示只读说明。 */
  @Builder
  private profileEditor() {
    Column({ space: 0 }) {
      if (MusicRepository.capabilities.profileEdit) {
        Row().height(26)
        UnderlinedField({
          value: this.nickname,
          onValueChange: (v: string): void => {
            this.nickname = v;
          },
          label: '昵称',
          placeholder: '显示在评论和账户卡片上',
          enterKey: EnterKeyType.Done,
          onImeAction: (): void => this.saveNickname(),
        })
        Row().height(14)
        InkButton({
          text: '保存昵称',
          onTap: (): void => this.saveNickname(),
          isEnabled: this.nickname.trim().length > 0,
          loading: this.vm.savingProfile,
        })
      }
      if (MusicRepository.capabilities.changePassword) {
        Row().height(30)
        Hairline()
        SettingRow({
          icon: 'lock',
          title: '修改密码',
          subtitle: '输入原密码后设置新密码',
          onTap: (): void => AppNav.openPassword(),
        })
      }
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
            Row().height(8)
            this.avatarBlock()

            if (MusicRepository.capabilities.profileEdit || MusicRepository.capabilities.changePassword) {
              this.profileEditor()
            } else {
              Row().height(26)
              InkText({
                text: '当前服务协议的账号资料由服务器维护，客户端只支持查看。',
                style: Typo.bodyMedium,
                color: Theme.ink.inkMuted,
              })
            }

            if (this.vm.error.length > 0) {
              Row().height(12)
              InkText({ text: this.vm.error, style: Typo.bodySmall, color: Theme.ink.danger })
            }

            Row().height(30)
            Hairline()
            Row({ space: 0 }) {
              InkGlyph({ name: 'logout', boxSize: 17, color: Theme.ink.inkMuted })
              Row().width(8).height(1)
              InkText({ text: '退出登录', style: Typo.labelLarge, color: Theme.ink.inkMuted })
            }
            .alignItems(VerticalAlign.Center)
            .borderRadius(25)
            .padding({ left: 14, right: 14, top: 11, bottom: 11 })
            .onClick((): void => {
              MusicRepository.logout();
              AppNav.pop();
            })

            Row().height(30 + AppNav.floatClearance)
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

      SecondaryTitleBar({ title: '账户', bar: this.bar })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.ink.canvas)
  }
}

/** 修改密码：账户页的二级页面，只放密码相关设置。 */
@ComponentV2
export struct PasswordScreen {
  @Local vm: AccountViewModel = new AccountViewModel();
  @Local oldPassword: string = '';
  @Local newPassword: string = '';
  @Local confirmPassword: string = '';
  @Local passwordHint: string = '';
  @Local bar: TopBarState = new TopBarState();

  private submit(): void {
    if (this.vm.savingPassword) {
      return;
    }
    if (this.oldPassword.length === 0) {
      this.passwordHint = '请输入原密码';
      return;
    }
    if (this.newPassword !== this.confirmPassword) {
      this.passwordHint = '两次输入的新密码不一致';
      return;
    }
    if (this.newPassword === this.oldPassword) {
      this.passwordHint = '新密码不能与原密码相同';
      return;
    }
    this.passwordHint = '';
    AppUI.keyboardHide();
    this.vm.changePassword(this.oldPassword, this.newPassword).then((ok: boolean): void => {
      if (!ok) {
        return;
      }
      AppUI.toast('密码已修改，请重新登录');
      MusicRepository.logout();
      AppNav.popToRoot();
    });
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column({ space: 0 }) {
        Scroll() {
          Column({ space: 0 }) {
            Row().height(AppTopBar.contentTop())
            Row().height(12)
            UnderlinedField({
              value: this.oldPassword,
              onValueChange: (v: string): void => {
                this.oldPassword = v;
              },
              label: '原密码',
              placeholder: '输入当前密码',
              isPassword: true,
              enterKey: EnterKeyType.Next,
            })
            Row().height(16)
            UnderlinedField({
              value: this.newPassword,
              onValueChange: (v: string): void => {
                this.newPassword = v;
              },
              label: '新密码',
              placeholder: '输入新密码',
              isPassword: true,
              enterKey: EnterKeyType.Next,
            })
            Row().height(16)
            UnderlinedField({
              value: this.confirmPassword,
              onValueChange: (v: string): void => {
                this.confirmPassword = v;
              },
              label: '确认新密码',
              placeholder: '再输入一次新密码',
              isPassword: true,
              enterKey: EnterKeyType.Done,
              onImeAction: (): void => this.submit(),
            })
            if (this.passwordHint.length > 0) {
              Row().height(10)
              InkText({ text: this.passwordHint, style: Typo.bodySmall, color: Theme.ink.danger })
            }
            Row().height(18)
            InkButton({
              text: '修改密码',
              onTap: (): void => this.submit(),
              isEnabled: this.oldPassword.length > 0 && this.newPassword.length > 0 &&
                this.confirmPassword.length > 0,
              loading: this.vm.savingPassword,
            })
            Row().height(10)
            InkText({
              text: '修改成功后所有设备都需要重新登录。',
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

      SecondaryTitleBar({ title: '修改密码', bar: this.bar })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.ink.canvas)
  }
}
