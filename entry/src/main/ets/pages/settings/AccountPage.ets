import photoAccessHelper from '@ohos.file.photoAccessHelper';
import { BusinessError } from '@kit.BasicServicesKit';
import { TokenStore } from '../../services/storage/tokenStore';
import { authenticationSession } from '../../services/auth/AuthenticationSession';
import { AuthFlowError } from '../../services/auth/AuthFailure';
import { observeCommunitySession } from '../../services/auth/CommunitySessionEvents';
import { GalleryUser } from '../../services/gallery/GalleryModels';
import { UserInfoResponse, UserRepository } from '../../services/user/userRepository';
import type { UpdateUserInfoRequest } from '../../services/user/UserModels';
import { galleryService } from '../../services/gallery/GalleryService';
import { Logger } from '../../utils/Logger';
import { uiBack, uiClear, uiPushUrl, uiReplaceUrl, uiShowToast } from '../../utils/uiContextBridge';
import { LoginHealthService, LoginHealthSummary } from '../../services/auth/LoginHealthService';
import {
  AccountDisplayModel,
  AccountDisplayUserInfo,
  AccountLoginActionItem,
  buildAccountDisplayModel,
  buildAccountDisplayModelFromCurrentUser,
  buildAccountLoginActionItem,
  resolveAccountDisplayAvatarMid,
} from '../../services/auth/AccountDisplayModel';

// ----------------------------------------------------------------------------
// 1. 主页面结构
// ----------------------------------------------------------------------------

@Entry
@Component
export struct AccountPage {
  // --- 状态管理 ---
  @State ifLogin: boolean = false;
  @State communityConnected: boolean = false;
  @State schoolStatusText: string = '未检查';
  @State communityStatusText: string = '未检查';
  @State lexueStatusText: string = '未检查';
  @State teachingCenterStatusText: string = '未检查';
  @State loginDetail: string = '';
  @State loginStatusText: string = '未登录';
  @State checkingLogin: boolean = false;
  @State updatingUserInfo: boolean = false;

  // 用户数据
  @State user: GalleryUser | null = null;
  @State userMotto: string = "";
  @State sid: string = "";
  private avatarMid: string | null = null;
  loginHealthService: LoginHealthService = new LoginHealthService();
  tokenStore: TokenStore = new TokenStore();
  userRepository: UserRepository = new UserRepository();
  uploadAvatar: (context: UIContext, uri: string) => Promise<string | null> = (context, uri) => galleryService.uploadImage(context, uri);
  pickAvatar: () => Promise<string[]> = async () => {
    const picker = new photoAccessHelper.PhotoViewPicker();
    return (await picker.select({ MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE, maxSelectNumber: 1 })).photoUris;
  };
  private readonly logger: Logger = new Logger('AccountPage');
  private active: boolean = false;
  private generation: number = 0;
  private stopCommunity: () => void = () => {};
  private profileGuard(): () => void {
    const check = authenticationSession.communityGuard();
    const generation = this.generation;
    return () => {
      check();
      if (!this.active || generation !== this.generation) throw new AuthFlowError('interaction_cancelled', '页面状态已改变');
    };
  }

  // --- 弹窗控制器 ---
  nicknameDialogController: CustomDialogController = new CustomDialogController({
    builder: EditDialog({
      title: '修改昵称',
      textValue: this.user?.nickname || '', // 安全访问
      onConfirm: (val: string) => {
        this.updateNickname(val);
      }
    }),
    alignment: DialogAlignment.Center,
    autoCancel: true,
    customStyle: true
  });

  mottoDialogController: CustomDialogController = new CustomDialogController({
    builder: EditDialog({
      title: '修改个性签名',
      textValue: this.userMotto,
      onConfirm: (val: string) => {
        this.updateMotto(val);
      }
    }),
    alignment: DialogAlignment.Center,
    autoCancel: true,
    customStyle: true
  });

  build() {
    Column() {
      // 1. TopBar
      Row() {
        Image($r('app.media.ic_chevron_left'))
          .width(24)
          .height(24)
          .fillColor($r('sys.color.ohos_id_color_text_primary'))
          .onClick(() => { uiBack(this.getUIContext()); })

        Text("账号设置")
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .margin({ left: 16 })
          .fontColor($r('sys.color.ohos_id_color_text_primary'))
      }
      .width('100%')
      .height(56)
      .padding({ left: 16 })
      .backgroundColor($r('sys.color.ohos_id_color_background'))

      // 2. 内容列表
      List() {
        // --- Group 1: 个人信息 ---
        if (this.communityConnected) {
          ListItem() {
            SettingsGroup({ title: "个人信息" }) {
              Column() {
                // 1. 头像
                SettingItem({
                  title: "头像",
                  enable: !this.updatingUserInfo,
                  onItemClick: () => { this.handlePickAvatar() },
                  // 【修复点 1】使用闭包包裹，确保 this 指向正确
                  customRightView: () => { this.AvatarView() }
                })
                Divider().color($r('sys.color.ohos_id_color_list_separator')).margin({ left: 16 })

                // 2. 昵称
                SettingItem({
                  title: "昵称",
                  // 【修复点 2】安全访问
                  valueText: this.user?.nickname || "",
                  enable: !this.updatingUserInfo,
                  onItemClick: () => { this.nicknameDialogController.open() }
                })
                Divider().color($r('sys.color.ohos_id_color_list_separator')).margin({ left: 16 })

                // 3. 个性签名
                SettingItem({
                  title: "个性签名",
                  valueText: this.userMotto,
                  enable: !this.updatingUserInfo,
                  onItemClick: () => { this.mottoDialogController.open() }
                })
                Divider().color($r('sys.color.ohos_id_color_list_separator')).margin({ left: 16 })

                // 4. 学号 (ReadOnly)
                SettingItem({
                  title: "学号",
                  valueText: this.sid,
                  showArrow: false
                })
                Divider().color($r('sys.color.ohos_id_color_list_separator')).margin({ left: 16 })

                // 5. UID (ReadOnly)
                SettingItem({
                  title: "UID",
                  // 【修复点 3】安全访问
                  valueText: this.user?.id || "",
                  showArrow: false
                })
              }
            }
          }
          .padding({ left: 16, right: 16, top: 16 })
        }

        // --- Group 2: 登录状态 ---
        ListItem() {
          SettingsGroup({ title: "登录状态" }) {
            Column() {
              // 1. 登录状态检查
              SettingItem({
                title: "登录状态检查",
                subTitle: '分别检查社区和学校业务连接，业务暂不可用时保留校园身份。',
                valueText: this.loginStatusText,
                enable: !this.checkingLogin,
                onItemClick: () => { this.handleCheckLogin() }
              })

              SettingItem({ title: '校园身份', valueText: this.schoolStatusText, showArrow: false })
              SettingItem({ title: 'BIT101 社区', valueText: this.communityStatusText, showArrow: false })
              SettingItem({ title: '乐学连接', valueText: this.lexueStatusText, showArrow: false })
              SettingItem({ title: '教务连接', valueText: this.teachingCenterStatusText, showArrow: false })
              if (this.loginDetail) {
                Text(this.loginDetail).fontSize(12).padding(16)
                  .fontColor($r('sys.color.ohos_id_color_text_secondary'))
              }
              SettingItem({ title: '连接账号', subTitle: '连接校园账号或 BIT101 社区',
                onItemClick: () => { this.openLogin(); } })
              Divider().color($r('sys.color.ohos_id_color_list_separator')).margin({ left: 16 })

              // 2. 退出登录 / 登录 / 重新登录
              SettingItem({
                title: this.loginActionItem().title,
                subTitle: this.loginActionItem().subTitle,
                onItemClick: () => { this.handleLoginAction() }
              })
              if (this.ifLogin && this.loginStatusText === '部分异常') {
                SettingItem({ title: '退出登录', subTitle: '清除校园和社区账号',
                  onItemClick: () => { this.handleLogout(); } })
              }
            }
          }
        }
        .padding({ left: 16, right: 16, top: 16, bottom: 32 })
      }
      .width('100%')
      .layoutWeight(1)
    }
    .height('100%')
    .backgroundColor($r('sys.color.ohos_id_color_sub_background'))
  }

  // --- ViewBuilders & Logic ---

  aboutToAppear() {
    this.active = true;
    this.stopCommunity = observeCommunitySession(() => { this.loadLocalLoginSnapshot(); });
    this.loadLocalLoginSnapshot();
  }
  aboutToDisappear(): void { this.active = false; this.generation++; this.stopCommunity(); }

  @Builder
  AvatarView() {
    // 【修复点 4】终极防御：如果 user 为空，给一个兜底，虽然上面改了调用方式应该不会空了
    if (this.user) {
      Image(this.user.avatar || $r('app.media.ic_face'))
        .width(40)
        .height(40)
        .borderRadius(20)
        .fillColor($r('sys.color.ohos_id_color_text_secondary'))
    } else {
      // user 尚未初始化时的占位
      Row().width(40).height(40).backgroundColor(Color.Gray).borderRadius(20)
    }
  }

  private async loadLocalLoginSnapshot(): Promise<void> {
    const generation = ++this.generation;
    const check = authenticationSession.communityGuard();
    try {
      const hasBit101Session = await this.tokenStore.isLoggedInBit101();
      const verified = await this.tokenStore.isSchoolIdentityVerified();
      check();
      if (!this.active || generation !== this.generation) return;
      this.communityConnected = hasBit101Session;
      this.schoolStatusText = verified ? '已验证' : '未验证';
      this.communityStatusText = hasBit101Session ? '已保存，待检查' : '未连接';
      this.lexueStatusText = '未检查';
      this.teachingCenterStatusText = '未检查';
      this.loginDetail = '';
      this.ifLogin = hasBit101Session || verified;
      this.loginStatusText = this.ifLogin ? '已登录' : '未登录';
      const userInfo = await this.tokenStore.getUserInfo<AccountDisplayUserInfo>();
      const persistedUsername: string = await this.tokenStore.getCommunityUsername() ?? '';
      check();
      if (!this.active || generation !== this.generation) return;
      const displayModel: AccountDisplayModel = buildAccountDisplayModel('', userInfo, persistedUsername);
      this.sid = displayModel.sid;
      this.user = displayModel.user;
      this.userMotto = displayModel.motto;
      this.avatarMid = resolveAccountDisplayAvatarMid(userInfo);
      if (hasBit101Session) {
        await this.loadRemoteCurrentUser();
      }
    } catch (error) {
      if (this.active && generation === this.generation) this.loginStatusText = '状态未知';
    }
  }

  private async loadRemoteCurrentUser(): Promise<void> {
    try {
      await this.fetchAndApplyRemoteCurrentUser();
    } catch (error) {
      this.logger.warn('加载远端用户资料失败', error);
    }
  }

  private async fetchAndApplyRemoteCurrentUser(): Promise<void> {
    const assertActive = this.profileGuard();
    const response: UserInfoResponse = await this.userRepository.getUserInfo('0');
    assertActive();
    const displayModel: AccountDisplayModel = buildAccountDisplayModelFromCurrentUser(this.sid, response);
    this.user = displayModel.user;
    this.userMotto = displayModel.motto;
    this.avatarMid = response.user.avatar.mid;
    if (displayModel.sid.length > 0) {
      this.sid = displayModel.sid;
    }
    const storedUserInfo: AccountDisplayUserInfo = {
      id: response.user.id,
      nickname: response.user.nickname,
      avatar: response.user.avatar,
      motto: response.user.motto,
      sid: this.sid,
    };
    await authenticationSession.serialize(async () => { assertActive(); await this.tokenStore.saveUserInfo(storedUserInfo); });
  }

  private async saveConfirmedProfile(request: UpdateUserInfoRequest, assertActive: () => void): Promise<void> {
    assertActive();
    const currentUser: GalleryUser | null = this.user;
    if (!currentUser) {
      throw new Error('当前用户资料不可用');
    }
    const confirmedUser: GalleryUser = {
      id: currentUser.id,
      nickname: request.nickname,
      avatar: currentUser.avatar,
      identity: currentUser.identity,
    };
    this.user = confirmedUser;
    this.userMotto = request.motto;
    this.avatarMid = request.avatar_mid;
    const storedUserInfo: AccountDisplayUserInfo = {
      id: confirmedUser.id,
      nickname: confirmedUser.nickname,
      avatar: {
        mid: request.avatar_mid,
        url: confirmedUser.avatar,
      },
      motto: request.motto,
      sid: this.sid,
    };
    await authenticationSession.serialize(async () => { assertActive(); await this.tokenStore.saveUserInfo(storedUserInfo); });
  }

  private async updateProfile(
    nickname: string | null,
    motto: string | null,
    avatarUri: string | null,
    successMessage: string,
  ): Promise<void> {
    if (this.updatingUserInfo || !this.user) {
      return;
    }

    this.updatingUserInfo = true;
    const assertActive = this.profileGuard();
    try {
      let nextAvatarMid: string;
      if (avatarUri !== null) {
        const uploadedMid = await this.uploadAvatar(this.getUIContext(), avatarUri);
        if (uploadedMid === null || uploadedMid.length === 0) {
          throw new Error('头像上传失败');
        }
        nextAvatarMid = uploadedMid;
      } else {
        if (this.avatarMid === null) {
          await this.fetchAndApplyRemoteCurrentUser();
        }
        nextAvatarMid = this.avatarMid ?? '';
      }

      const currentUser: GalleryUser | null = this.user;
      if (!currentUser) {
        throw new Error('当前用户资料不可用');
      }
      const request: UpdateUserInfoRequest = {
        nickname: nickname ?? currentUser.nickname,
        motto: motto ?? this.userMotto,
        avatar_mid: nextAvatarMid,
      };

      assertActive();
      await this.userRepository.updateUserInfo(request);
      assertActive();
      try {
        await this.fetchAndApplyRemoteCurrentUser();
      } catch (refreshError) {
        this.logger.warn('资料已更新，但刷新远端资料失败', refreshError);
        await this.saveConfirmedProfile(request, assertActive);
      }
      uiShowToast(this.getUIContext(), { message: successMessage });
    } catch (error) {
      this.logger.error('更新用户资料失败', error);
      uiShowToast(this.getUIContext(), { message: '更新失败' });
    } finally {
      this.updatingUserInfo = false;
    }
  }

  private async updateNickname(value: string): Promise<void> {
    await this.updateProfile(value, null, null, '昵称更新成功');
  }

  private async updateMotto(value: string): Promise<void> {
    await this.updateProfile(null, value, null, '个性签名更新成功');
  }

  private loginActionItem(): AccountLoginActionItem {
    return buildAccountLoginActionItem(this.ifLogin, this.loginStatusText);
  }

  async handleCheckLogin() {
    this.checkingLogin = true;
    uiShowToast(this.getUIContext(), { message: "正在检查登录状态..." });
    try {
      const summary: LoginHealthSummary = await this.loginHealthService.checkLogin();
      this.ifLogin = summary.bit101.ok || summary.school.ok;
      this.communityConnected = summary.bit101.ok;
      this.schoolStatusText = summary.school.ok ? '已验证' : '未验证';
      this.communityStatusText = summary.bit101.ok ? '已连接' : summary.bit101.message;
      this.lexueStatusText = summary.lexue?.ok ? '已连接' : (summary.lexue?.message ?? '未检查');
      this.teachingCenterStatusText = summary.jxzx.ok ? '已连接' : summary.jxzx.message;
      this.loginDetail = summary.detail;
      this.loginStatusText = summary.statusText;
      uiShowToast(this.getUIContext(), { message: summary.toastText });
    } catch (error) {
      this.loginStatusText = '状态未知';
      uiShowToast(this.getUIContext(), { message: '检查暂未完成，已保存账号保持不变' });
    } finally {
      this.checkingLogin = false;
    }
  }

  async handleLogout() {
    await this.loginHealthService.clearLoginState();
    this.ifLogin = false;
    this.loginStatusText = '未登录';
    this.sid = '';
    uiClear(this.getUIContext());
    uiReplaceUrl(this.getUIContext(), { url: 'pages/LoginPage' });
  }

  handleLoginAction() {
    const item: AccountLoginActionItem = this.loginActionItem();
    if (item.kind === 'logout') {
      this.handleLogout();
      return;
    }
    this.openLogin();
  }

  private openLogin(): void {
    uiPushUrl(this.getUIContext(), {
      url: 'pages/LoginPage',
      params: { redirect: 'pages/settings/AccountPage' },
    });
  }

  async handlePickAvatar(): Promise<void> {
    try {
      const assertActive = this.profileGuard();
      const files = await this.pickAvatar();
      assertActive();
      if (files.length > 0) {
        const uri = files[0];
        await this.updateProfile(null, null, uri, '头像更新成功');
      }
    } catch (err) {
      const error = err as BusinessError;
      this.logger.error(
        'PhotoViewPicker failed, code=' + error.code + ', message=' + error.message,
      );
      uiShowToast(this.getUIContext(), { message: '图片选择失败' });
    }
  }
}


// ----------------------------------------------------------------------------
// 2. 组件封装
// ----------------------------------------------------------------------------

@Component
struct SettingsGroup {
  @Prop title: string;
  @BuilderParam content: () => void;

  build() {
    Column() {
      if (this.title) {
        Text(this.title)
          .fontSize(14)
          .fontColor($r('sys.color.ohos_id_color_text_primary'))
          .fontWeight(FontWeight.Medium)
          .margin({ bottom: 8, left: 4 })
          .width('100%')
      }

      Column() {
        this.content()
      }
      .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
      .borderRadius(12)
      .clip(true)
    }
    .width('100%')
  }
}

@Component
struct SettingItem {
  @Prop title: string;
  @Prop subTitle: string = "";
  @Prop valueText: string = "";
  @Prop showArrow: boolean = true;
  @Prop enable: boolean = true;

  @BuilderParam customRightView?: () => void;

  onItemClick: () => void = () => {};

  build() {
    Row() {
      Column() {
        Text(this.title)
          .fontSize(16)
          .fontColor(this.enable ? $r('sys.color.ohos_id_color_text_primary') : $r('sys.color.ohos_id_color_text_tertiary'))

        if (this.subTitle) {
          Text(this.subTitle)
            .fontSize(12)
            .fontColor($r('sys.color.ohos_id_color_text_secondary'))
            .margin({ top: 4 })
            .lineHeight(16)
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .padding({ right: 12 })

      if (this.customRightView) {
        this.customRightView()
      } else if (this.valueText) {
        Text(this.valueText)
          .fontSize(14)
          .fontColor($r('sys.color.ohos_id_color_text_secondary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }

      if (this.showArrow) {
        Image($r('app.media.ic_chevron_right'))
          .width(20)
          .height(20)
          .margin({ left: 4 })
          .fillColor(this.enable ? $r('sys.color.ohos_id_color_text_tertiary') : Color.Transparent)
      } else {
        Row().width(4)
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 56 })
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
    .backgroundColor(Color.Transparent)
    .opacity(this.enable ? 1 : 0.6)
    .enabled(this.enable)
    .onClick(() => {
      if (this.enable) {
        this.onItemClick();
      }
    })
  }
}

@CustomDialog
struct EditDialog {
  controller: CustomDialogController;
  title: string = '';
  @State textValue: string = '';
  onConfirm: (val: string) => void = () => {};

  build() {
    Column() {
      Text(this.title)
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('sys.color.ohos_id_color_text_primary'))
        .padding({ top: 24, bottom: 16, left: 24, right: 24 })
        .width('100%')

      TextInput({ text: this.textValue, placeholder: '' })
        .width('90%')
        .height(56)
        .margin({ bottom: 24 })
        .borderRadius(8)
        .backgroundColor(Color.Transparent)
        .border({ width: 1, color: $r('sys.color.ohos_id_color_text_tertiary'), radius: 8 })
        .onChange((value: string) => {
          this.textValue = value;
        })

      Row() {
        Button("取消", { type: ButtonType.Normal })
          .onClick(() => { this.controller.close() })
          .backgroundColor(Color.Transparent)
          .fontColor($r('sys.color.ohos_id_color_text_primary'))
          .layoutWeight(1)

        Button("确定", { type: ButtonType.Normal })
          .onClick(() => {
            this.onConfirm(this.textValue);
            this.controller.close();
          })
          .backgroundColor(Color.Transparent)
          .fontColor($r('sys.color.ohos_id_color_text_primary'))
          .layoutWeight(1)
      }
      .width('100%')
      .height(52)
      .margin({ bottom: 8 })
    }
    .backgroundColor($r('sys.color.ohos_id_color_dialog_bg'))
    .borderRadius(28)
    .width('80%')
  }
}
