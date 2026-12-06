import { DebugCase } from './DebugCase';
import { loadDebugCredentials } from './DebugCredentials';
import { LoginCoordinator, LoginPath } from '../services/auth/LoginCoordinator';
import { classifyAuthFailure } from '../services/auth/AuthFailure';
import { pauseAutomaticLoginForManualAuthentication } from '../services/auth/AutomaticLogin';
import { LoginHealthService } from '../services/auth/LoginHealthService';
import { TokenStore } from '../services/storage/tokenStore';
import { UserRepository } from '../services/user/userRepository';
import { MessageRepository } from '../services/message/MessageRepository';
import { MESSAGE_TYPES } from '../services/message/MessageModels';
import { GalleryService, PostersMode } from '../services/gallery/GalleryService';
import { ReactionService } from '../services/gallery/ReactionService';
import { filterPosters, filterComments } from '../services/gallery/GalleryFilter';
import { defaultGallerySettings } from '../services/storage/GallerySettingsStore';
import { Bit101Client, RCP_BASE_URL } from '../core/network/bit101Session';
import { redactLogMessage } from '../services/log/LogBuffer';

/** Real services only. Logs contain counts/statuses, never account or content values. */
export class AccountAcceptanceCase extends DebugCase {
  readonly name = 'Real account acceptance';
  constructor(private readbackOnly: boolean = false) { super(); }

  async run(): Promise<void> {
    const credentials = loadDebugCredentials();
    const failures: string[] = [];
    pauseAutomaticLoginForManualAuthentication(true);
    try {
      const stored = new TokenStore();
      const schoolOwner = await stored.getUsername();
      const communityOwner = await stored.getCommunityUsername();
      this.logInfo('PREFLIGHT schoolOwnerMatches=' + (!schoolOwner || schoolOwner === credentials.TEST_USERNAME) +
        ' communityOwnerMatches=' + (!communityOwner || communityOwner === credentials.TEST_USERNAME));
      this.assertTrue((!schoolOwner || schoolOwner === credentials.TEST_USERNAME) &&
        (!communityOwner || communityOwner === credentials.TEST_USERNAME),
        'Existing account differs; use an isolated device');
      const paths: LoginPath[] = this.readbackOnly ? [] : ['community_password', 'school', 'community_identity'];
      for (const path of paths) {
        await this.step(path, failures, async () => {
          const store = new TokenStore();
          const schoolBefore = await store.getUsername();
          const communityBefore = await store.getFakeCookie();
          const result = await new LoginCoordinator().login({
            sid: credentials.TEST_USERNAME, password: credentials.TEST_PASSWORD,
            path, connectCommunity: false,
          });
          this.assertTrue(result.ok, 'Login did not succeed');
          if (path === 'school') {
            this.assertTrue(result.schoolOk && !result.bit101Ok, 'School domain result mismatch');
            this.assertTrue(await store.getFakeCookie() === communityBefore, 'School login changed community session');
            this.assertTrue(result.lexueOk === true && result.teachingCenterOk === true &&
              result.warnings?.length === 0, 'School business recovery incomplete');
            this.logInfo('SCHOOL mode=' + result.mode + ' calendarEvents=' + result.syncedCalendarCount);
          } else {
            this.assertTrue(result.bit101Ok && !result.schoolOk, 'Community domain result mismatch');
            this.assertTrue(await store.getUsername() === schoolBefore, 'Community login changed school owner');
            this.assertTrue((await new UserRepository().getUserInfo()).own, 'Community profile is not own');
          }
        });
      }
      await this.step('profile_same_value_write', failures, async () => {
        const users = new UserRepository();
        const before = await users.getUserInfo();
        // Exercise all three fields without changing the user's public profile.
        await users.updateUserInfo({ nickname: before.user.nickname, motto: before.user.motto,
          avatar_mid: before.user.avatar.mid });
        const after = await users.getUserInfo();
        this.assertTrue(after.own && after.user.id === before.user.id &&
          after.user.nickname === before.user.nickname && after.user.motto === before.user.motto &&
          after.user.avatar.mid === before.user.avatar.mid, 'Profile round trip mismatch');
        this.logInfo('PROFILE fields=3 consistent=true');
      });
      const messages = new MessageRepository();
      for (const type of MESSAGE_TYPES) {
        await this.step('messages_' + type, failures, async () => {
          const first = await messages.getMessages(type);
          const lastId = first.length ? first[first.length - 1].id : undefined;
          const second = lastId ? await messages.getMessages(type, lastId) : [];
          this.assertTrue(second.every(item => !first.some(previous => previous.id === item.id)),
            'Message cursor repeated items');
          this.logInfo('MESSAGES type=' + type + ' first=' + first.length + ' second=' + second.length +
            ' coverage=' + (first.length ? 'populated' : 'empty'));
        });
      }
      await this.step('unread_and_relations', failures, async () => {
        const total = await messages.getUnreadTotal();
        const counts = await messages.getUnreadCounts();
        const users = new UserRepository();
        const following = await users.getFollowings();
        const followers = await users.getFollowers();
        this.logInfo('COUNTS unread=' + total + ' categories=' +
          (counts.like + counts.comment + counts.follow + counts.system) +
          ' following=' + following.length + ' followers=' + followers.length);
      });
      await this.step('gallery_filter_and_comments', failures, async () => {
        const client = new Bit101Client({ baseUrl: RCP_BASE_URL, debug: false, timeoutMs: 15000 });
        const response = await client.get('/posters', { query: { page: 0, mode: 'search', order: 'NEW', uid: -1 } });
        this.logInfo('GALLERY status=' + response.statusCode);
        this.assertTrue(response.statusCode === 200, 'Poster service rejected request');
        const posters = await new GalleryService(undefined, RCP_BASE_URL, client).getPosters(PostersMode.Newest);
        this.assertTrue(posters.length > 0, 'No real poster sample');
        const settings = defaultGallerySettings();
        settings.hiddenUids = [posters[0].user.id];
        const visible = filterPosters(posters, 'hot', settings);
        this.assertTrue(visible.length < posters.length &&
          visible.every(item => item.user.id !== posters[0].user.id), 'Real poster filtering failed');
        const target = posters.find(item => item.commentNum > 0);
        this.assertTrue(!!target, 'No commented poster sample');
        if (!target) return;
        const reactions = new ReactionService(client);
        const first = await reactions.getCommentsForPoster(Number(target.id), 'old', 0);
        const second = await reactions.getCommentsForPoster(Number(target.id), 'old', 1);
        this.assertTrue(first.length > 0, 'Empty comment sample');
        this.assertTrue(second.every(item => !first.some(previous => previous.id === item.id)),
          'Comment pagination repeated items');
        settings.hiddenUids = [first[0].user.id];
        const filtered = filterComments(first, settings);
        this.assertTrue(filtered.length < first.length && filtered.every(item => item.user.id !== first[0].user.id),
          'Real comment filtering failed');
        this.logInfo('GALLERY posters=' + posters.length + ' visible=' + visible.length +
          ' commentsFirst=' + first.length + ' commentsSecond=' + second.length);
      });
      await this.step('health', failures, async () => {
        const health = await new LoginHealthService().checkLogin({ clearWhenInvalid: false });
        this.logInfo('HEALTH community=' + health.bit101.status + ' school=' + health.school.status +
          ' teaching=' + health.jxzx.status + ' lexue=' + health.lexue?.status);
        this.assertTrue(health.ok, 'At least one live domain is unhealthy');
      });
    } finally {
      credentials.TEST_PASSWORD = '';
      pauseAutomaticLoginForManualAuthentication(false);
    }
    this.assertTrue(failures.length === 0, 'Failed steps: ' + failures.join(','));
  }

  private async step(name: string, failures: string[], operation: () => Promise<void>): Promise<void> {
    try {
      await operation();
      this.logInfo('STEP PASS ' + name);
    } catch (error) {
      failures.push(name);
      const failure = error as Error;
      this.logWarn('STEP FAIL ' + name + ' kind=' + classifyAuthFailure(failure) +
        ' detail=' + redactLogMessage(failure.message));
    }
  }
}
