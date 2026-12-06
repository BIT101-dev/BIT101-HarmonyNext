import { HttpClient } from '../../main/ets/core/network/httpClient';
import { TokenStore } from '../../main/ets/services/storage/tokenStore';
import { UserRepository } from '../../main/ets/services/user/userRepository';
import { MessageRepository } from '../../main/ets/services/message/MessageRepository';
import { UnreadStore } from '../../main/ets/services/message/UnreadStore';
import { PosterRepository } from '../../main/ets/services/gallery/PosterRepository';
import { Poster } from '../../main/ets/services/gallery/GalleryModels';
import { LoginHealthService, LoginHealthSummary } from '../../main/ets/services/auth/LoginHealthService';
import { GalleryService } from '../../main/ets/services/gallery/GalleryService';
import RcpSession from '../../main/ets/core/network/rcpSession';
import { ReactionService } from '../../main/ets/services/gallery/ReactionService';
import { GallerySettingsStore } from '../../main/ets/services/storage/GallerySettingsStore';
import { PosterListState } from '../../main/ets/services/gallery/PosterListState';
import { PostersMode } from '../../main/ets/services/gallery/GalleryService';

export const fixtureOrigin = 'http://127.0.0.1:19742';
class FixtureTokens extends TokenStore {
  async getFakeCookie(): Promise<string> { return 'fixture-only'; }
  async getCommunityUsername(): Promise<string> { return 'fixture'; }
  async isSchoolIdentityVerified(): Promise<boolean> { return false; }
  async saveUserInfo(_user: Object): Promise<void> {}
  async getUserInfo<T>(): Promise<T | null> { return null; }
}
class EmptyPosters extends PosterRepository {
  async getPostersOfUser(_uid: number, _page: number): Promise<Poster[]> { return []; }
}
class FixtureHealth extends LoginHealthService {
  async clearLoginState(): Promise<void> {}
  async checkLogin(): Promise<LoginHealthSummary> { throw new Error('Fixture is offline'); }
}
export const fixtureTokens = new FixtureTokens();
export const fixtureUser = new UserRepository({ baseUrl: fixtureOrigin, tokenStore: fixtureTokens });
export const fixturePosters = new EmptyPosters();
export const fixtureHealth = new FixtureHealth();
const fixtureRcp = new RcpSession({ baseUrl: fixtureOrigin, timeoutMs: 5000, defaultHeaders: { 'fake-cookie': 'fixture-only' } });
export const fixtureGallery = new GalleryService(fixtureTokens, fixtureOrigin, fixtureRcp);
export const fixtureReactions = new ReactionService(fixtureRcp);
export const fixtureSettings = new GallerySettingsStore({ read: async () => '', write: async () => {} });
export const fixturePostRepository = new PosterRepository(fixtureRcp,
  () => fixtureTokens.getFakeCookie(), () => fixtureSettings.snapshot());
export const fixtureMessages = new MessageRepository(new HttpClient(fixtureOrigin), fixtureTokens);
export const fixtureUnread = new UnreadStore(fixtureMessages);
