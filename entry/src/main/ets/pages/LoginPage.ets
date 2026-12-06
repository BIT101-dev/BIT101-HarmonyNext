// entry/src/main/ets/pages/LoginPage.ets
import { Logger } from '../utils/Logger';
import { uiGetParams, uiReplaceUrl } from '../utils/uiContextBridge';
import { LoginCoordinator, LoginPath } from '../services/auth/LoginCoordinator';
import { AuthFailureKind, classifyAuthFailure } from '../services/auth/AuthFailure';
import { SmsChallengeDialogHost } from '../components/auth/SmsVerificationDialog';
import { createSecureCredentialStore, createCommunityCredentialStore } from '../services/storage/CredentialStorePlatform';
import { applyCommunityCredentialChoice } from '../services/auth/CommunityCredentialPolicy';
import { applyLoginCredentialChoice } from '../services/auth/LoginCredentialPolicy';
import { drainAuthenticationRefresh } from '../core/network/AuthRetryHook';
import { pauseAutomaticLoginForManualAuthentication } from '../services/auth/AutomaticLogin';
import { common } from '@kit.AbilityKit';
import { LengthMetrics } from '@kit.ArkUI';

interface RedirectParams {
  redirect?: string
  redirectParams?: Object
}

@Entry
@Component
export struct LoginPage {
  private logger = new Logger('LoginPage');
  @State sid: string = ''        // 学号
  @State password: string = ''   // 明文密码
  @State webvpnImageCaptcha: string = '' // WebVPN 图形验证码（允许留空）
  @State busy: boolean = false   // 加载态
  @State msg: string = ''        // 成功/失败提示
  @State saveCredentials: boolean = false;
  @State saveCommunityCredentials: boolean = false;

  @State loginPath: LoginPath = 'school';
  @State schoolReady: boolean = false;
  @State credentialChoiceFailed: boolean = false;
  loginCoordinator: LoginCoordinator = new LoginCoordinator();
  chooseCredentials: (community: boolean, enabled: boolean, username: string, password: string) => Promise<void> =
    async (community, enabled, username, password) => {
      const context = this.getUIContext().getHostContext() as common.Context;
      if (community) await applyCommunityCredentialChoice(createCommunityCredentialStore(context), enabled, username, password);
      else await applyLoginCredentialChoice(createSecureCredentialStore(context), enabled, { username, password });
    };
  onSchoolCommitted: (username: string) => void = username => { AppStorage.setOrCreate('current_username', username); };
  onEnter?: () => Promise<void>;

  private pageActive: boolean = false;
  aboutToAppear(): void { this.pageActive = true; }
  aboutToDisappear(): void { this.pageActive = false; this.loginCoordinator.cancel(); }

  private async enterApp(): Promise<void> {
    if (this.onEnter) { await this.onEnter(); return; }
    const p = uiGetParams(this.getUIContext()) as RedirectParams;
    await uiReplaceUrl(this.getUIContext(), {
      url: p?.redirect || 'pages/Index', params: p?.redirectParams,
    });
  }

  private async enterCampus(): Promise<void> {
    this.loginCoordinator.cancel();
    if (this.onEnter) { await this.onEnter(); return; }
    await uiReplaceUrl(this.getUIContext(), { url: 'pages/Index' });
  }

  private async onLogin() {
    if (this.busy) return
    this.busy = true
    this.msg = ''
    this.schoolReady = false;
    this.credentialChoiceFailed = false;
    const username = this.sid.trim();
    const password = this.password;

    try {
      pauseAutomaticLoginForManualAuthentication(true);
      await drainAuthenticationRefresh();
      if (!this.pageActive) return;
      const result = await this.loginCoordinator.login({
        sid: username,
        password,
        isActive: () => this.pageActive,
        path: this.loginPath,
        captcha: this.webvpnImageCaptcha,
        onSchoolReady: async () => {
          try {
            await this.chooseCredentials(false, this.saveCredentials, username, password);
          } catch (_) {
            this.credentialChoiceFailed = true;
          }
          this.schoolReady = true;
          this.msg = this.credentialChoiceFailed
            ? '校园登录成功，但安全凭据保存或清除失败，请重试' : '校园登录成功，正在连接 BIT101…';
          this.onSchoolCommitted(username);
          this.password = '';
        },
        onCommunityReady: async () => {
          if (this.loginPath !== 'community_password') return;
          try {
            await this.chooseCredentials(true, this.saveCommunityCredentials, username, password);
          } catch (_) {
            this.credentialChoiceFailed = true;
            this.msg = 'BIT101 登录成功，但安全凭据保存或清除失败，请重试';
          }
        },
      });

      if (!this.pageActive) return;
      if (result.ok) {
        this.password = '';
        if (this.credentialChoiceFailed) return;
        if (result.schoolOk && result.warnings && result.warnings.length > 0) {
          this.msg = result.warnings.join('；') + (result.bit101Ok ? '' : '；BIT101 暂未连接');
          return;
        }
        if (result.schoolOk && !result.bit101Ok) {
          this.msg = '校园登录成功，BIT101 暂未连接，可进入校园功能';
          return;
        }
        this.msg = result.schoolOk ? '校园与 BIT101 登录成功' : 'BIT101 登录成功';
        await this.enterApp();
        return;
      }

      const bit101Text = result.bit101Ok ? 'OK' : 'FAIL'
      const schoolText = result.schoolOk ? 'OK' : 'FAIL'
      this.msg = `登录失败：BIT101=${bit101Text}，School=${schoolText}`

    } catch (e) {
      if (!this.pageActive) return;
      const error: Error = e instanceof Error ? e : new Error(String(e));
      const kind: AuthFailureKind = classifyAuthFailure(error);
      this.msg = this.messageForFailure(kind);
      this.logger.error('login failed, kind=', kind);
    } finally {
      pauseAutomaticLoginForManualAuthentication(false);
      this.busy = false
    }
  }

  private messageForFailure(kind: AuthFailureKind): string {
    switch (kind) {
      case 'invalid_credentials':
        return '账号或密码错误';
      case 'sms_required':
        return '短信验证码错误或已失效，请重新登录';
      case 'interaction_required':
        return '登录需要短信验证，请在前台重试';
      case 'interaction_cancelled':
        return this.schoolReady ? '校园登录成功，社区连接已取消' : '已取消登录验证';
      case 'interaction_timeout':
        return '短信验证已超时，请重新登录';
      case 'captcha_required':
        return '需要验证码';
      case 'rate_limited':
        return '操作过于频繁，请稍后再试';
      case 'network_transient':
        return '网络异常，请稍后重试';
      case 'server_transient':
        return '服务暂时不可用，请稍后重试';
    }
    return '登录失败，请稍后重试';
  }

  build() {
    Scroll() {
      this.LoginForm()
    }.height('100%').width('100%').align(Alignment.Top)
  }

  @Builder LoginForm() {
    Column({ space: 12 }) {
      SmsChallengeDialogHost()

      Text('登录 BIT101')
        .fontSize(22).fontWeight(FontWeight.Bold).margin({ bottom: 8 })

      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Center,
        space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) } }) {
        Button('校园账号').enabled(!this.busy && this.loginPath !== 'school')
          .onClick(() => { this.loginPath = 'school'; this.msg = ''; this.schoolReady = false; })
        Button('BIT101 统一认证').enabled(!this.busy && this.loginPath !== 'community_identity')
          .onClick(() => { this.loginPath = 'community_identity'; this.msg = ''; this.schoolReady = false; })
        Button('BIT101 密码').enabled(!this.busy && this.loginPath !== 'community_password')
          .onClick(() => { this.loginPath = 'community_password'; this.msg = ''; this.schoolReady = false; })
      }
      Text(this.loginPath === 'school' ? '校园登录后尝试连接社区；社区不可用时仍可使用校园功能。'
        : '仅连接 BIT101 社区，不会登录学校或修改已保存的学校凭据。')
        .fontSize(12).fontColor($r('sys.color.ohos_id_color_text_secondary'))

      TextInput({ placeholder: '学号', text: this.sid })
        .id('login-sid')
        .enabled(!this.busy)
        .onChange(v => this.sid = v)

      TextInput({ placeholder: this.loginPath === 'community_password' ? 'BIT101 密码' : '统一身份认证密码', text: this.password })
        .id('login-password')
        .enabled(!this.busy)
        .type(InputType.Password)
        .onChange(v => this.password = v)

      if (this.loginPath !== 'community_password') {
        TextInput({ placeholder: 'WebVPN 图形验证码（若需要，可留空）', text: this.webvpnImageCaptcha })
          .enabled(!this.busy)
          .onChange(v => this.webvpnImageCaptcha = v)
      }
      if (this.loginPath === 'school') {
        Row({ space: 8 }) {
          Toggle({ type: ToggleType.Switch, isOn: this.saveCredentials })
            .enabled(!this.busy).onChange((value: boolean) => { this.saveCredentials = value; })
          Text('安全保存凭据用于会话恢复（默认关闭）').fontSize(13).layoutWeight(1)
        }
        Text('凭据仅加密保存在本机，清理缓存后需重新登录；短信验证需要手动登录。')
          .fontSize(12).fontColor($r('sys.color.ohos_id_color_text_secondary'))
      }
      if (this.loginPath === 'community_password') {
        Row({ space: 8 }) {
          Toggle({ type: ToggleType.Switch, isOn: this.saveCommunityCredentials })
            .enabled(!this.busy).onChange((value: boolean) => { this.saveCommunityCredentials = value; })
          Text('安全保存社区凭据用于续期（默认关闭）').fontSize(13).layoutWeight(1)
        }
        Text('验证成功后仅加密保存社区密码摘要；清理缓存或退出登录后删除。')
          .fontSize(12).fontColor($r('sys.color.ohos_id_color_text_secondary'))
      }
      Row({ space: 8 }) {
        Button(this.busy ? '处理中…' : '登录')
          .id('login-submit')
          .type(ButtonType.Capsule)
          .enabled(!this.busy && !!this.sid && !!this.password)
          .onClick(() => this.onLogin())
      }

      if (this.schoolReady) {
        Button('进入校园').id('login-campus').onClick(() => this.enterCampus())
      }
      if (this.msg) {
        Text(this.msg)
          .fontColor(this.schoolReady || this.msg === 'BIT101 登录成功'
            ? $r('sys.color.ohos_id_color_text_primary') : $r('sys.color.ohos_id_color_warning'))
          .fontSize(14)
          .maxLines(5) // 增加行数以显示详细错误
      }
    }.padding(16)
  }
}
