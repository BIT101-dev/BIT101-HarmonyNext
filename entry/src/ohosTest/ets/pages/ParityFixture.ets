import webview from '@ohos.web.webview';
import { WebPage } from '../../../main/ets/components/web/WebPage';
import { WebNavigationState } from '../../../main/ets/components/web/WebNavigationModel';
import { SmsChallengeDialogHost } from '../../../main/ets/components/auth/SmsVerificationDialog';
import { globalSmsChallengeCoordinator } from '../../../main/ets/services/auth/SmsChallengeCoordinator';
import MePage from '../../../main/ets/pages/MePage';
import { AccountPage } from '../../../main/ets/pages/settings/AccountPage';
import { fixtureTokens, fixtureUser, fixturePosters, fixtureUnread, fixtureHealth, fixtureMessages, fixtureGallery } from '../CommunityFixture';
import { fixtureSettings, fixtureReactions, fixturePostRepository } from '../CommunityFixture';
import { PostersMode } from '../../../main/ets/services/gallery/GalleryService';
import { PostersTabPage } from '../../../main/ets/components/gallery/PostersTabPage';
import { PosterListState } from '../../../main/ets/services/gallery/PosterListState';
import { SystemCalendarCase } from '../../../main/ets/debug/SystemCalendarCase';
import { LoginPage } from '../../../main/ets/pages/LoginPage';
import { LoginCoordinator } from '../../../main/ets/services/auth/LoginCoordinator';
import { LoginFixture } from '../LoginFixture';
import { PosterDetailPage } from '../../../main/ets/pages/PosterDetailPage';
import { MessagePage } from '../../../main/ets/pages/MessagePage';
import fs from '@ohos.file.fs';
import { util } from '@kit.ArkTS';
import { HuksCredentialCipher } from '../../../main/ets/services/storage/HuksCredentialCipher';
import { UpdateDialog } from '../../../main/ets/components/settings/UpdateChecker';
import { VersionInfo } from '../../../main/ets/services/version/VersionModels';
import { MapCanvas } from '../../../main/ets/components/map/MapCanvas';
import { createTileCache } from '../../../main/ets/services/map/TileCachePlatform';
import { TileCacheService } from '../../../main/ets/services/map/TileCacheService';
import { common } from '@kit.AbilityKit';
@Entry
@Component
struct ParityFixture {
  private readonly navigation = new WebNavigationState();
  private controller = new webview.WebviewController();
  @State private browser: boolean = false;
  @State private status: string = '';
  @State private panel: string = '';
  private mapController = new webview.WebviewController();
  private cache?: TileCacheService;
  private misses: number = 0;
  @State private listState: PosterListState = new PosterListState(PostersMode.Newest, fixturePostRepository, fixtureSettings);
  aboutToAppear(): void {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const path = ctx.cacheDir + '/parity-ui-original.json';
    if (!fs.accessSync(path)) {
      const view: Record<string, number> = { 'x': AppStorage.get<number>('last_map_x') ?? 0.822685,
        'y': AppStorage.get<number>('last_map_y') ?? 0.37956, 'zoom': AppStorage.get<number>('last_map_zoom') ?? 16 };
      const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY);
      try { fs.writeSync(file.fd, JSON.stringify(view)); } finally { fs.closeSync(file); }
    }
  }
  private cleanup(): void {
    this.listState.deactivate();
    this.browser = false; this.panel = '';
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const original = ctx.cacheDir + '/parity-ui-original.json';
    if (fs.accessSync(original)) {
      const view: Record<string, number> = JSON.parse(fs.readTextSync(original));
      AppStorage.setOrCreate('last_map_x', view['x']); AppStorage.setOrCreate('last_map_y', view['y']);
      AppStorage.setOrCreate('last_map_zoom', view['zoom']); fs.unlinkSync(original);
    }
    for (const name of ['parity-huks-envelope.json', 'parity-avatar.jpg']) {
      const path = ctx.cacheDir + '/' + name; if (fs.accessSync(path)) fs.unlinkSync(path);
    }
    this.status = '测试数据已清理';
  }
  private login = new LoginFixture();
  private coordinator = new LoginCoordinator(this.login);
  @State private forced: boolean = false;
  private readonly latest: VersionInfo = { versionCode: 2, versionName: '2.0-fixture', minVersionCode: 1,
    minVersionName: '1', message: '本机测试更新说明', url: 'https://bit101-fixture.invalid/update', platform: 'harmonyos' };
  private dialog = new CustomDialogController({ autoCancel: false,
    builder: UpdateDialog({ latest: this.latest, forced: this.forced,
      onUpdate: () => { this.status = '更新操作已触发'; this.dialog.close(); },
      onIgnore: () => { this.status = '忽略操作已触发'; this.dialog.close(); } }) });

  private async fixturePhoto(): Promise<string[]> {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const data = await ctx.resourceManager.getRawFileContent('avatar.jpg');
    const path = ctx.cacheDir + '/parity-avatar.jpg';
    const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    try { fs.writeSync(file.fd, data.buffer); } finally { fs.closeSync(file); }
    return [path];
  }

  private async credentialRoundtrip(write: boolean): Promise<void> {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const path = ctx.cacheDir + '/parity-huks-envelope.json';
    const cipher = new HuksCredentialCipher();
    if (write) {
      const encrypted = await cipher.encrypt(new util.TextEncoder().encodeInto('fixture-only-验证'));
      const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try { fs.writeSync(file.fd, encrypted); } finally { fs.closeSync(file); }
      this.status = '密文已保存';
    } else {
      const value = await cipher.decrypt(fs.readTextSync(path));
      this.status = util.TextDecoder.create('utf-8').decodeToString(value) === 'fixture-only-验证' ? '密文读回成功' : '读回失败';
      value.fill(0);
      fs.unlinkSync(path);
    }
  }

  private showMap(offline: boolean): void {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.misses = 0;
    this.cache = createTileCache(ctx.cacheDir, offline ? { fetch: async () => {
      this.misses++; throw new Error('Offline fixture');
    } } : undefined);
    this.mapController = new webview.WebviewController();
    this.browser = false;
    this.panel = 'map';
  }

  private async measureMap(): Promise<void> {
    const value = await this.mapController.runJavaScript('JSON.stringify({lat:map.getCenter().lat,lng:map.getCenter().lng,zoom:map.getZoom(),rendered:Array.from(document.querySelectorAll("img.leaflet-tile-loaded")).filter(i=>i.complete && i.naturalWidth>0).length})');
    this.status = value + ' misses=' + this.misses;
  }

  private async challenge(): Promise<void> {
    try {
      const code = await globalSmsChallengeCoordinator.createHandler({ timeoutMs: 60000 })({
        phone: '', maskedPhone: '测试手机', purpose: 'password_second_factor',
      });
      this.status = code === '123456' ? '测试验证通过' : '短信验证码错误或已失效';
    } catch (error) { this.status = (error as Error).name; }
  }

  build() {
    Column() {
      SmsChallengeDialogHost()
      Row() {
        Button(this.browser ? '关闭网页' : '打开网页').onClick(() => {
          if (!this.browser) this.controller = new webview.WebviewController();
          this.browser = !this.browser;
        })
        Button('测试短信').onClick(() => { this.challenge(); })
        Button('网页后退').onClick(() => { if (this.browser && this.controller.accessBackward()) this.controller.backward(); })
      }
      Text(this.status).height(44).maxLines(2)
      Row() {
        Button('个人布局').onClick(() => { this.panel = this.panel === 'mine' ? '' : 'mine'; this.browser = false; })
        Button('资料编辑').onClick(() => { this.panel = this.panel === 'account' ? '' : 'account'; this.browser = false; })
        Button('四类消息').onClick(() => { this.panel = 'messages'; this.browser = false; })
      }
      Row() {
        Button('写测试凭据').onClick(() => { this.credentialRoundtrip(true); })
        Button('读测试凭据').onClick(() => { this.credentialRoundtrip(false); })
        Button('系统日历').onClick(async () => {
          try { await new SystemCalendarCase().run(); this.status = '系统日历写入去重清理通过'; }
          catch (error) { this.status = (error as Error).message; }
        })
      }
      Row() {
        Button('普通更新').onClick(() => { this.forced = false; this.dialog.open(); })
        Button('强制更新').onClick(() => { this.forced = true; this.dialog.open(); })
      }
      Row() {
        Button('登录演练').onClick(() => { this.panel = 'login'; this.browser = false; })
        Button('登录计数').onClick(() => { this.status = 'school=' + this.login.schoolCommits + ' community=' + this.login.communityCommits; })
        Button('评论演练').onClick(() => { this.panel = this.panel === 'poster' ? '' : 'poster'; this.browser = false; })
        Button('切换屏蔽').onClick(() => {
          const settings = fixtureSettings.snapshot();
          settings.hiddenUids = settings.hiddenUids.length ? [] : ['42'];
          fixtureSettings.save(settings);
        })
      }
      Row() {
        Button('在线图').onClick(() => { this.showMap(false); })
        Button('离线图').onClick(() => { this.showMap(true); })
        Button('读视口').onClick(() => { if (this.panel === 'map') this.measureMap(); })
        Button('清理演练').onClick(() => { this.cleanup(); })
      }
      Button('列表演练').onClick(() => {
        this.panel = 'posts'; this.browser = false;
        try { this.listState.activate(); this.listState.refresh(); this.status = '列表已打开'; }
        catch (error) { this.status = (error as Error).message; }
      })
      if (this.browser) {
        WebPage({ url: 'http://127.0.0.1:19742/', allowInitialOrigin: true,
          navigation: this.navigation, controller: this.controller }).layoutWeight(1)
      } else if (this.panel === 'mine') {
        MePage({ userRepo: fixtureUser, posterRepo: fixturePosters, tokenStore: fixtureTokens,
          unread: fixtureUnread, clearSession: async () => {} }).layoutWeight(1)
      } else if (this.panel === 'account') {
        AccountPage({ userRepository: fixtureUser, tokenStore: fixtureTokens, loginHealthService: fixtureHealth,
          pickAvatar: () => this.fixturePhoto(), uploadAvatar: (context: UIContext, uri: string) => fixtureGallery.uploadImage(context, uri) }).layoutWeight(1)
      } else if (this.panel === 'messages') {
        MessagePage({ counters: fixtureUnread, source: fixtureMessages }).layoutWeight(1)
      } else if (this.panel === 'login') {
        LoginPage({ loginCoordinator: this.coordinator, chooseCredentials: async () => {},
          onSchoolCommitted: () => {}, onEnter: async () => { this.status = '进入校园演练成功'; this.panel = ''; } }).layoutWeight(1)
      } else if (this.panel === 'poster') {
        PosterDetailPage({ initialPostId: 1, gallery: fixtureGallery, reactions: fixtureReactions,
          settings: fixtureSettings, pickImages: _max => this.fixturePhoto() }).layoutWeight(1)
      } else if (this.panel === 'posts') {
        PostersTabPage({ state: this.listState }).layoutWeight(1)
      } else if (this.panel === 'map') {
        MapCanvas({ controller: this.mapController, tileCache: this.cache }).layoutWeight(1)
      }
    }.width('100%').height('100%')
  }
}
