import { communitySessionRevision, observeCommunitySession } from '../../services/auth/CommunitySessionEvents';
import { canOpenExternalWebUrl, isHttpWebUrl, shouldShowWebError, WebNavigationState, WebScrollPosition } from './WebNavigationModel';
import { uiShowToast } from '../../utils/uiContextBridge';
import { observeWebLogout, webSessionRevision } from '../../services/auth/WebLogout';
import web_webview from '@ohos.web.webview';
import common from '@ohos.app.ability.common';
import Want from '@ohos.app.ability.Want';
import { Logger } from '../../utils/Logger';
import { handleFileSelect } from './WebUtils';
import {
  buildWebSessionInjectionScript,
  parseWebSessionSyncAction,
  isAllowedInWebView,
  shouldInjectBit101Session,
  WebSessionModel,
  WebSessionState,
  WebThemeMode,
} from './WebSessionModel';

@Component
export struct WebPage {
  @Prop url: string;
  @Prop allowInitialOrigin: boolean = false;
  @StorageLink('themeIsDark') themeIsDark: boolean = false;
  navigation: WebNavigationState = new WebNavigationState();
  @State initialUrl: string = '';
  private restoreScroll: WebScrollPosition | null = null;
  private restoreUrl: string = '';
  private attached: boolean = false;
  private alive: boolean = true;
  private loadGeneration: number = 0;
  @State progress: number = 0;
  @State isLoading: boolean = true;
  @State sessionReady: boolean = false;
  @State errorMessage: string = '';
  @State sessionState: WebSessionState = {
    fakeCookie: '',
    username: '',
    credentialState: 'unavailable',
  };

  controller: web_webview.WebviewController = new web_webview.WebviewController();
  onTitleChange: (title: string) => void = () => {};

  private readonly logger: Logger = new Logger('WebPage');
  private readonly sessionModel: WebSessionModel = new WebSessionModel();
  private readonly context: common.UIAbilityContext =
    this.getUIContext().getHostContext() as common.UIAbilityContext;
  @State sessionRefreshPending: boolean = false;
  private stopSession: () => void = () => {};
  private syncGeneration: number = 0;
  private pendingScripts: Set<Promise<string>> = new Set();
  private stopLogout: () => void = () => {};
  private sessionRevision: number = webSessionRevision();

  aboutToAppear(): void {
    this.stopLogout = observeWebLogout(async () => {
      this.loadGeneration++;
      this.sessionRevision = webSessionRevision();
      this.navigation.clear();
      this.restoreScroll = null; this.restoreUrl = '';
      this.syncGeneration++;
      this.sessionRefreshPending = false;
      if (this.attached) this.controller.stop();
      this.sessionReady = false;
      this.errorMessage = '已退出登录，点击重试以重新打开网页';
      this.isLoading = false;
      this.attached = false;
      await Promise.allSettled(Array.from(this.pendingScripts));
    });
    if (this.sessionRevision !== webSessionRevision()) {
      this.navigation.clear();
      this.sessionRevision = webSessionRevision();
    }
    this.stopSession = observeCommunitySession(() => {
      if (this.alive && this.attached && this.sessionReady) {
        this.syncSessionAfterLoad(this.controller.getUrl(), false);
      }
    });
    this.alive = true;
    this.initialUrl = this.navigation.url || this.url;
    if (!isHttpWebUrl(this.initialUrl) || !isAllowedInWebView(this.initialUrl, this.url, this.allowInitialOrigin)) {
      this.errorMessage = '链接无效'; this.isLoading = false; return;
    }
    if (this.navigation.url) {
      this.restoreUrl = this.navigation.url;
      this.restoreScroll = { x: this.navigation.scroll.x, y: this.navigation.scroll.y };
    }
    this.prepareSession();
  }

  aboutToDisappear(): void {
    const stopLogout = this.stopLogout;
    // A disappearing view may still have a queued JS write. Keep its logout
    // listener until those writes finish so logout can drain them before clearing.
    Promise.allSettled(Array.from(this.pendingScripts)).then(() => { stopLogout(); });
    this.stopSession();
    this.syncGeneration++;
    this.alive = false; this.loadGeneration++;
    if (!this.attached || this.sessionRevision !== webSessionRevision() || !this.sessionReady) return;
    try {
      this.navigation.recordUrl(this.controller.getUrl());
      this.navigation.recordHistory(this.controller.serializeWebState());
    } catch (error) { this.logger.error('Save Web browsing state failed', error); }
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.sessionReady) {
        Web({
          src: this.navigation.history ? '' : this.initialUrl,
          controller: this.controller,
        })
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .fileAccess(false)
          .imageAccess(true)
          .mixedMode(MixedMode.None)
          .onlineImageAccess(true)
          .zoomAccess(false)
          .databaseAccess(true)
          .onControllerAttached(() => {
            this.attached = true;
            if (this.navigation.history) {
              try { this.controller.restoreWebState(this.navigation.history); }
              catch (_) { this.navigation.history = null; this.controller.loadUrl(this.initialUrl); }
            }
          })
          .onScroll((event) => {
            if (event) this.navigation.recordScroll(event.xOffset, event.yOffset);
          })
          .onRefreshAccessedHistory((event) => {
            if (event) this.navigation.recordUrl(event.url);
          })
          .onPageBegin((event) => {
            this.loadGeneration++;
            this.isLoading = true;
            this.progress = 0;
            this.errorMessage = '';
            this.logger.debug('Page loading started');
          })
          .onPageEnd((event) => {
            this.isLoading = false;
            this.progress = 100;
            this.navigation.recordUrl(event.url);
            this.syncSessionAfterLoad(event.url);
          })
          .onLoadIntercept((event) => {
            if (!event) {
              return false;
            }
            const targetUrl: string = event.data.getRequestUrl();
            if (isAllowedInWebView(targetUrl, this.url, this.allowInitialOrigin)) {
              return false;
            }
            if (event.data.isMainFrame()) this.openExternal(targetUrl);
            return true;
          })
          .onShowFileSelector((event) => {
            if (!event) {
              return false;
            }
            handleFileSelect(event);
            return true;
          })
          .onProgressChange((event) => {
            if (event) {
              this.progress = event.newProgress;
              if (this.progress === 100) {
                this.isLoading = false;
              }
            }
          })
          .onTitleReceive((event) => {
            if (event && event.title) {
              this.onTitleChange(event.title);
            }
          })
          .onDownloadStart((event) => {
            if (!event) return;
            if (isHttpWebUrl(event.url)) this.openExternal(event.url);
            else uiShowToast(this.getUIContext(), { message: '此下载链接暂无法打开' });
          })
          .onHttpErrorReceive((event) => {
            if (event && shouldShowWebError(event.request.isMainFrame(), event.response.getResponseCode())) {
              this.isLoading = false; this.errorMessage = '页面暂时无法访问，请重试';
            }
          })
          .onErrorReceive((event) => {
            if (!event || !shouldShowWebError(event.request.isMainFrame())) return;
            this.isLoading = false;
            this.errorMessage = '页面加载失败';
            this.logger.error('Web resource error, code=' + event.error.getErrorCode());
          })
          .width('100%')
          .height('100%')
          .backgroundColor($r('sys.color.ohos_id_color_background'))
      } else {
        Column() {
          if (!this.errorMessage) {
            LoadingProgress()
              .width(32)
              .height(32)
              .color(this.themeIsDark ? '#FF9A57' : '#007DFF')
          }
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
      }

      if (this.isLoading && this.progress < 100) {
        Progress({ value: this.progress, total: 100, type: ProgressType.Linear })
          .color(this.themeIsDark ? '#FF9A57' : '#007DFF')
          .width('100%')
          .height(2)
      }

      if (this.sessionRefreshPending && !this.errorMessage) {
        Row({ space: 12 }) {
          Text('登录状态已续期，刷新后生效')
            .fontSize(14)
            .fontColor($r('sys.color.ohos_id_color_text_primary'))
            .layoutWeight(1)
          Button('刷新')
            .id('web-session-refresh')
            .onClick(() => { this.syncSessionAfterLoad(this.controller.getUrl(), true); })
        }
        .padding(12)
        .width('100%')
        .backgroundColor($r('sys.color.ohos_id_color_background'))
      }

      if (this.errorMessage.length > 0) {
        Column({ space: 16 }) {
          Text(this.errorMessage)
            .fontSize(16)
            .fontColor($r('sys.color.ohos_id_color_text_secondary'))
          Button('重试')
            .onClick(() => {
              this.errorMessage = '';
              this.isLoading = true;
              if (this.attached && this.sessionReady) this.controller.refresh();
              else this.prepareSession();
            })
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor($r('sys.color.ohos_id_color_background'))
      }
    }
    .width('100%')
    .height('100%')
  }

  private async prepareSession(): Promise<void> {
    const revision = webSessionRevision();
    const generation = ++this.syncGeneration;
    if (!isHttpWebUrl(this.initialUrl) || !isAllowedInWebView(this.initialUrl, this.url, this.allowInitialOrigin)) {
      this.isLoading = false; this.errorMessage = '链接无效'; return;
    }
    try {
      const session = await this.sessionModel.load();
      if (!this.alive || revision !== webSessionRevision() || generation !== this.syncGeneration) return;
      if (this.navigation.bindSession(session.username, !!session.fakeCookie, revision)) {
        this.restoreScroll = null; this.restoreUrl = ''; this.initialUrl = this.url;
      }
      this.sessionState = session;
    } catch (error) {
      if (!this.alive || revision !== webSessionRevision() || generation !== this.syncGeneration) return;
      this.logger.error('Load Web session failed', error);
      this.errorMessage = '登录状态读取失败，请重试';
      this.isLoading = false;
    } finally {
      if (this.alive && revision === webSessionRevision() && generation === this.syncGeneration && !this.errorMessage) this.sessionReady = true;
    }
  }

  private async syncSessionAfterLoad(pageUrl: string, pageLoaded: boolean = true): Promise<void> {
    const generation = this.loadGeneration;
    const sync = ++this.syncGeneration;
    const logoutRevision = webSessionRevision();
    const revision = communitySessionRevision();
    if (shouldInjectBit101Session(pageUrl)) {
      let accountTransition: boolean = false;
      try {
        const session = await this.sessionModel.load();
        if (!this.alive || !this.sessionReady || sync !== this.syncGeneration || generation !== this.loadGeneration ||
          logoutRevision !== webSessionRevision() || revision !== communitySessionRevision() || this.controller.getUrl() !== pageUrl) return;
        const accountChanged = this.navigation.bindSession(session.username, !!session.fakeCookie, logoutRevision) ||
          session.username !== this.sessionState.username || (!!this.sessionState.fakeCookie && !session.fakeCookie);
        accountTransition = accountChanged;
        if (accountChanged) {
          this.navigation.clear(); this.restoreScroll = null; this.restoreUrl = '';
          this.controller.stop();
          this.controller.clearHistory();
        }
        this.sessionState = session;
        const themeMode: WebThemeMode = this.themeIsDark ? 'dark' : 'light';
        const script = this.controller.runJavaScript(buildWebSessionInjectionScript(session, themeMode, pageUrl, pageLoaded, revision));
        this.pendingScripts.add(script);
        let result: string;
        try { result = await script; } finally { this.pendingScripts.delete(script); }
        if (!this.alive || sync !== this.syncGeneration || generation !== this.loadGeneration ||
          logoutRevision !== webSessionRevision() || revision !== communitySessionRevision()) return;
        const action = parseWebSessionSyncAction(result);
        this.sessionRefreshPending = action === 'refresh';
        if (action === 'reload' || accountChanged) {
          this.controller.refresh();
          return;
        }
      } catch (error) {
        this.logger.error('Sync Web session failed', error);
        if (accountTransition && this.alive && sync === this.syncGeneration && logoutRevision === webSessionRevision()) {
          this.sessionReady = false; this.attached = false;
          this.sessionRefreshPending = false; this.isLoading = false;
          this.errorMessage = '登录状态已改变，请重新打开网页';
        }
      }
    }
    if (this.restoreScroll && this.restoreUrl === pageUrl && generation === this.loadGeneration) {
      try { this.controller.scrollTo(this.restoreScroll.x, this.restoreScroll.y); }
      catch (error) { this.logger.error('Restore Web scroll failed', error); }
    }
    if (generation === this.loadGeneration) this.restoreScroll = null;
  }

  private async openExternal(targetUrl: string): Promise<void> {
    if (!canOpenExternalWebUrl(targetUrl)) {
      uiShowToast(this.getUIContext(), { message: '此链接暂无法打开' }); return;
    }
    try {
      const want: Want = {
        action: 'ohos.want.action.viewData',
        entities: ['entity.system.browsable'],
        uri: targetUrl,
      };
      await this.context.startAbility(want);
    } catch (error) {
      this.logger.error('Open external URL failed', error);
      uiShowToast(this.getUIContext(), { message: '未能打开外部链接，请重试' });
    }
  }
}
